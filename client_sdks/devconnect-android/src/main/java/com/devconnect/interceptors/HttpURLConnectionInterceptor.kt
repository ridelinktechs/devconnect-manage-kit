package com.devconnect.interceptors

import com.devconnect.DevConnect
import com.devconnect.core.CapturedBody
import com.devconnect.core.Reports
import java.io.ByteArrayOutputStream
import java.io.FilterInputStream
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.util.UUID
import java.util.concurrent.atomic.AtomicBoolean
import javax.net.ssl.HostnameVerifier
import javax.net.ssl.HttpsURLConnection
import javax.net.ssl.SSLSocketFactory

/**
 * Wrapper for HttpURLConnection that auto-reports to DevConnect.
 *
 * For apps that use HttpURLConnection directly (or Volley, which uses it internally).
 *
 * Usage:
 * ```kotlin
 * // Instead of:
 * val conn = URL("https://api.example.com/data").openConnection() as HttpURLConnection
 *
 * // Use:
 * val conn = DevConnectHttpURLConnection.open("https://api.example.com/data")
 * ```
 *
 * For Volley:
 * ```kotlin
 * // Create a custom HurlStack that wraps connections
 * val stack = object : HurlStack() {
 *     override fun createConnection(url: URL): HttpURLConnection {
 *         return DevConnectHttpURLConnection.wrap(super.createConnection(url))
 *     }
 * }
 * val queue = Volley.newRequestQueue(context, stack)
 * ```
 *
 * The app reads the whole response as the server sent it; DevConnect keeps
 * a copy of the first bytes as they go by and reports once the body ends.
 */
object DevConnectHttpURLConnection {

    fun open(url: String): HttpURLConnection = wrap(URL(url).openConnection() as HttpURLConnection)

    /**
     * [conn], reporting to DevConnect. An [HttpsURLConnection] stays one, so
     * code that casts it (Volley's `HurlStack` with an `SSLSocketFactory`)
     * keeps working. While DevConnect is disabled [conn] comes back as is.
     */
    fun wrap(conn: HttpURLConnection): HttpURLConnection = when {
        !DevConnect.isActive || conn is TrackedConnection || conn is TrackedHttpsConnection -> conn
        conn is HttpsURLConnection -> TrackedHttpsConnection(conn)
        else -> TrackedConnection(conn)
    }

    /** One connection's events: the start when it connects, the end once its body is read. */
    private class Report(private val inner: HttpURLConnection) {
        private val requestId = UUID.randomUUID().toString()
        private val startTime = System.currentTimeMillis()
        private val started = AtomicBoolean(false)
        private val completed = AtomicBoolean(false)
        @Volatile private var headers: Map<String, Any?> = emptyMap()
        private var input: InputStream? = null

        fun start() {
            if (!started.compareAndSet(false, true)) return
            // Request headers can't be read once connected.
            headers = runCatching { headerMap(inner.requestProperties) }.getOrDefault(emptyMap())
            Reports.reportNetworkStart(
                requestId = requestId,
                method = inner.requestMethod ?: "GET",
                url = inner.url.toString(),
                headers = headers,
                body = null,
                // The body the app writes isn't captured, so it can't be sent again.
                bodyReplayable = !inner.doOutput,
            )
        }

        @Synchronized
        fun input(): InputStream {
            start()
            input?.let { return it }
            val stream = try {
                inner.inputStream
            } catch (e: IOException) {
                // 4xx/5xx throw here; their body comes from getErrorStream.
                val code = runCatching { inner.responseCode }.getOrDefault(-1)
                if (code < 400) complete(null, 0, true, e.message ?: e.toString())
                throw e
            }
            return Tee(stream) { bytes, total, eof -> complete(bytes, total, eof, null) }.also { input = it }
        }

        fun error(): InputStream? {
            start()
            val stream = inner.errorStream ?: return null
            return Tee(stream) { bytes, total, eof -> complete(bytes, total, eof, null) }
        }

        /** The app is done with the connection: report it if it went out and nothing ended it yet. */
        fun end() {
            if (started.get()) complete(null, 0, true, null)
        }

        fun complete(prefix: ByteArray?, total: Long, eof: Boolean, error: String?) {
            if (!completed.compareAndSet(false, true)) return
            start()
            val body = prefix?.let { CapturedBody.of(it, total, inner.contentType, complete = eof) }
            Reports.reportNetworkComplete(
                requestId = requestId,
                method = inner.requestMethod ?: "GET",
                url = inner.url.toString(),
                statusCode = runCatching { inner.responseCode }.getOrDefault(0),
                startTime = startTime,
                requestHeaders = headers,
                responseHeaders = runCatching { headerMap(inner.headerFields) }.getOrNull(),
                requestBody = null,
                responseBody = body?.value,
                error = error,
                bodyReplayable = !inner.doOutput,
                bodyTruncated = body?.truncated == true,
            )
        }

        private fun headerMap(fields: Map<String?, List<String>>?): Map<String, Any?> =
            fields.orEmpty().entries
                .filter { it.key != null }
                .associate { (k, v) -> k!! to (if (v.size == 1) v[0] else v.toList()) }
    }

    /** Hands the app every byte of [stream] while keeping the first ones; [done] runs once, at the end or on close. */
    private class Tee(
        stream: InputStream,
        private val done: (ByteArray, Long, Boolean) -> Unit,
    ) : FilterInputStream(stream) {
        private val keep = CapturedBody.keepBytes()
        private val copy = ByteArrayOutputStream()
        private var total = 0L
        private val finished = AtomicBoolean(false)

        override fun read(): Int = super.read().also {
            if (it == -1) {
                finish(true)
            } else {
                total++
                if (copy.size() < keep) copy.write(it)
            }
        }

        override fun read(b: ByteArray, off: Int, len: Int): Int = super.read(b, off, len).also {
            if (it == -1) {
                finish(true)
            } else {
                total += it
                val room = keep - copy.size()
                if (room > 0) copy.write(b, off, minOf(it, room))
            }
        }

        override fun skip(n: Long): Long {
            val buffer = ByteArray(8 * 1024)
            var left = n
            while (left > 0) {
                val read = read(buffer, 0, minOf(left, buffer.size.toLong()).toInt())
                if (read < 0) break
                left -= read
            }
            return n - left
        }

        override fun markSupported() = false

        override fun close() {
            try {
                super.close()
            } finally {
                finish(false)
            }
        }

        private fun finish(eof: Boolean) {
            if (finished.compareAndSet(false, true)) done(copy.toByteArray(), total, eof)
        }
    }

    private class TrackedConnection(private val inner: HttpURLConnection) : HttpURLConnection(inner.url) {
        val report = Report(inner)

        override fun connect() {
            report.start()
            inner.connect()
        }

        override fun disconnect() {
            report.end()
            inner.disconnect()
        }

        override fun getInputStream(): InputStream = report.input()
        override fun getErrorStream(): InputStream? = report.error()
        override fun getOutputStream(): OutputStream {
            report.start()
            return inner.outputStream
        }
        override fun getResponseCode(): Int {
            report.start()
            return inner.responseCode
        }
        override fun getResponseMessage(): String? {
            report.start()
            return inner.responseMessage
        }
        override fun getURL(): URL = inner.url
        override fun usingProxy(): Boolean = inner.usingProxy()
        override fun setRequestMethod(method: String?) { inner.requestMethod = method }
        override fun getRequestMethod(): String = inner.requestMethod
        override fun setRequestProperty(key: String?, value: String?) = inner.setRequestProperty(key, value)
        override fun addRequestProperty(key: String?, value: String?) = inner.addRequestProperty(key, value)
        override fun getRequestProperty(key: String?): String? = inner.getRequestProperty(key)
        override fun getRequestProperties(): MutableMap<String, MutableList<String>> = inner.requestProperties
        override fun getHeaderField(name: String?): String? = inner.getHeaderField(name)
        override fun getHeaderField(n: Int): String? = inner.getHeaderField(n)
        override fun getHeaderFieldKey(n: Int): String? = inner.getHeaderFieldKey(n)
        override fun getHeaderFields(): MutableMap<String, MutableList<String>> = inner.headerFields
        override fun getContentType(): String? = inner.contentType
        override fun getContentLength(): Int = inner.contentLength
        override fun getContentLengthLong(): Long = inner.contentLengthLong
        override fun getContentEncoding(): String? = inner.contentEncoding
        override fun setDoOutput(doOutput: Boolean) { inner.doOutput = doOutput }
        override fun getDoOutput(): Boolean = inner.doOutput
        override fun setDoInput(doInput: Boolean) { inner.doInput = doInput }
        override fun getDoInput(): Boolean = inner.doInput
        override fun setConnectTimeout(timeout: Int) { inner.connectTimeout = timeout }
        override fun getConnectTimeout(): Int = inner.connectTimeout
        override fun setReadTimeout(timeout: Int) { inner.readTimeout = timeout }
        override fun getReadTimeout(): Int = inner.readTimeout
        override fun setUseCaches(usecaches: Boolean) { inner.useCaches = usecaches }
        override fun getUseCaches(): Boolean = inner.useCaches
        override fun setIfModifiedSince(ifmodifiedsince: Long) { inner.ifModifiedSince = ifmodifiedsince }
        override fun getIfModifiedSince(): Long = inner.ifModifiedSince
        override fun setInstanceFollowRedirects(followRedirects: Boolean) {
            inner.instanceFollowRedirects = followRedirects
        }
        override fun getInstanceFollowRedirects(): Boolean = inner.instanceFollowRedirects
        override fun setChunkedStreamingMode(chunklen: Int) = inner.setChunkedStreamingMode(chunklen)
        override fun setFixedLengthStreamingMode(contentLength: Int) = inner.setFixedLengthStreamingMode(contentLength)
        override fun setFixedLengthStreamingMode(contentLength: Long) = inner.setFixedLengthStreamingMode(contentLength)
        override fun toString(): String = inner.toString()
    }

    /** [TrackedConnection] for HTTPS: the same, plus the TLS getters and setters. */
    private class TrackedHttpsConnection(private val inner: HttpsURLConnection) : HttpsURLConnection(inner.url) {
        private val tracked = TrackedConnection(inner)

        override fun getCipherSuite(): String = inner.cipherSuite
        override fun getLocalCertificates(): Array<java.security.cert.Certificate>? = inner.localCertificates
        override fun getServerCertificates(): Array<java.security.cert.Certificate> = inner.serverCertificates
        override fun getPeerPrincipal(): java.security.Principal = inner.peerPrincipal
        override fun getLocalPrincipal(): java.security.Principal? = inner.localPrincipal
        override fun setSSLSocketFactory(sf: SSLSocketFactory?) { inner.sslSocketFactory = sf }
        override fun getSSLSocketFactory(): SSLSocketFactory = inner.sslSocketFactory
        override fun setHostnameVerifier(v: HostnameVerifier?) { inner.hostnameVerifier = v }
        override fun getHostnameVerifier(): HostnameVerifier = inner.hostnameVerifier

        override fun connect() = tracked.connect()
        override fun disconnect() = tracked.disconnect()
        override fun getInputStream(): InputStream = tracked.inputStream
        override fun getErrorStream(): InputStream? = tracked.errorStream
        override fun getOutputStream(): OutputStream = tracked.outputStream
        override fun getResponseCode(): Int = tracked.responseCode
        override fun getResponseMessage(): String? = tracked.responseMessage
        override fun getURL(): URL = inner.url
        override fun usingProxy(): Boolean = inner.usingProxy()
        override fun setRequestMethod(method: String?) { inner.requestMethod = method }
        override fun getRequestMethod(): String = inner.requestMethod
        override fun setRequestProperty(key: String?, value: String?) = inner.setRequestProperty(key, value)
        override fun addRequestProperty(key: String?, value: String?) = inner.addRequestProperty(key, value)
        override fun getRequestProperty(key: String?): String? = inner.getRequestProperty(key)
        override fun getRequestProperties(): MutableMap<String, MutableList<String>> = inner.requestProperties
        override fun getHeaderField(name: String?): String? = inner.getHeaderField(name)
        override fun getHeaderField(n: Int): String? = inner.getHeaderField(n)
        override fun getHeaderFieldKey(n: Int): String? = inner.getHeaderFieldKey(n)
        override fun getHeaderFields(): MutableMap<String, MutableList<String>> = inner.headerFields
        override fun getContentType(): String? = inner.contentType
        override fun getContentLength(): Int = inner.contentLength
        override fun getContentLengthLong(): Long = inner.contentLengthLong
        override fun getContentEncoding(): String? = inner.contentEncoding
        override fun setDoOutput(doOutput: Boolean) { inner.doOutput = doOutput }
        override fun getDoOutput(): Boolean = inner.doOutput
        override fun setDoInput(doInput: Boolean) { inner.doInput = doInput }
        override fun getDoInput(): Boolean = inner.doInput
        override fun setConnectTimeout(timeout: Int) { inner.connectTimeout = timeout }
        override fun getConnectTimeout(): Int = inner.connectTimeout
        override fun setReadTimeout(timeout: Int) { inner.readTimeout = timeout }
        override fun getReadTimeout(): Int = inner.readTimeout
        override fun setUseCaches(usecaches: Boolean) { inner.useCaches = usecaches }
        override fun getUseCaches(): Boolean = inner.useCaches
        override fun setIfModifiedSince(ifmodifiedsince: Long) { inner.ifModifiedSince = ifmodifiedsince }
        override fun getIfModifiedSince(): Long = inner.ifModifiedSince
        override fun setInstanceFollowRedirects(followRedirects: Boolean) {
            inner.instanceFollowRedirects = followRedirects
        }
        override fun getInstanceFollowRedirects(): Boolean = inner.instanceFollowRedirects
        override fun setChunkedStreamingMode(chunklen: Int) = inner.setChunkedStreamingMode(chunklen)
        override fun setFixedLengthStreamingMode(contentLength: Int) = inner.setFixedLengthStreamingMode(contentLength)
        override fun setFixedLengthStreamingMode(contentLength: Long) = inner.setFixedLengthStreamingMode(contentLength)
        override fun toString(): String = inner.toString()
    }
}
