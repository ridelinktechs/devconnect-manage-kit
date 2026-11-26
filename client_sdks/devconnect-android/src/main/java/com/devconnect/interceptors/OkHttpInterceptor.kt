package com.devconnect.interceptors

import com.devconnect.DevConnect
import okhttp3.Response
import com.devconnect.core.CapturedBody
import com.devconnect.core.Reports
import okio.buffer
import java.util.UUID
import java.util.concurrent.atomic.AtomicBoolean

/**
 * OkHttp Interceptor that auto-captures all HTTP requests for DevConnect.
 *
 * Works with:
 * - OkHttp direct usage
 * - Retrofit (uses OkHttp)
 * - Firebase (uses OkHttp on Android)
 * - OAuth2 token requests
 * - Glide/Coil image loading
 *
 * Usage:
 * ```kotlin
 * val client = OkHttpClient.Builder()
 *     .addInterceptor(DevConnect.okHttpInterceptor())
 *     .build()
 * ```
 *
 * For Retrofit:
 * ```kotlin
 * val retrofit = Retrofit.Builder()
 *     .client(client)
 *     .baseUrl("https://api.example.com/")
 *     .build()
 * ```
 */
class OkHttpInterceptor : okhttp3.Interceptor {
    override fun intercept(chain: okhttp3.Interceptor.Chain): Response {
        if (!DevConnect.isActive) return chain.proceed(chain.request())
        val requestId = UUID.randomUUID().toString()
        val request = chain.request()
        OkHttpCalls.remember(requestId, chain.call())
        val startTime = System.currentTimeMillis()

        // Extract request info
        val method = request.method.uppercase()
        val url = request.url.toString()

        // Request headers — redact Authorization / Cookie / Set-Cookie
        // before forwarding to the desktop UI. The previous implementation
        // forwarded these verbatim, leaking bearer tokens, session cookies,
        // and CSRF tokens into a network log visible to anyone with access
        // to the desktop inspector.
        val reqHeaders = mutableMapOf<String, String>()
        request.headers.forEach { (name, value) ->
            reqHeaders[name] = redactHeader(name, value)
        }

        val requestBody = captureRequestBody(request.body)

        // Detect special request types and tag
        val tag = when {
            url.contains("firebaseio.com") -> "Firebase"
            url.contains("googleapis.com/identitytoolkit") -> "Firebase Auth"
            url.contains("googleapis.com/oauth2") -> "OAuth2"
            url.contains("googleapis.com/token") -> "OAuth2"
            url.contains("/oauth") || url.contains("/token") -> "OAuth2"
            url.contains("fcm.googleapis.com") -> "FCM"
            else -> null
        }

        Reports.reportNetworkStart(
            requestId = requestId,
            method = method,
            url = url,
            headers = reqHeaders,
            body = requestBody.value,
            bodyReplayable = requestBody.replayable,
            bodyTruncated = requestBody.truncated,
        )

        // Log special requests
        tag?.let { DevConnect.log("$it request: $method $url", it) }

        // Execute the request
        return try {
            // Desktop-set throttling; failing here reports like a real failure.
            DevConnect.applyNetworkConditions()
            val response = chain.proceed(request)

            // Response headers — same redaction pass.
            val resHeaders = mutableMapOf<String, String>()
            response.headers.forEach { (name, value) ->
                resHeaders[name] = redactHeader(name, value)
            }

            captureResponse(response) { body ->
                Reports.reportNetworkComplete(
                    requestId = requestId,
                    method = method,
                    url = url,
                    statusCode = response.code,
                    startTime = startTime,
                    requestHeaders = reqHeaders,
                    responseHeaders = resHeaders,
                    requestBody = requestBody.value,
                    responseBody = body.value,
                    error = null,
                    bodyReplayable = requestBody.replayable,
                    bodyTruncated = requestBody.truncated || body.truncated,
                )
            }
        } catch (e: Exception) {
            Reports.reportNetworkComplete(
                requestId = requestId,
                method = method,
                url = url,
                statusCode = 0,
                startTime = startTime,
                requestHeaders = reqHeaders,
                responseHeaders = null,
                requestBody = requestBody.value,
                responseBody = null,
                error = e.message ?: e.toString(),
                bodyReplayable = requestBody.replayable,
                bodyTruncated = requestBody.truncated,
            )
            throw e
        }
    }

    /** A captured body: its value for the desktop (text, a placeholder or a multipart map) and the §6 flags. */
    private class Captured(val value: Any?, val truncated: Boolean, val replayable: Boolean) {
        constructor(body: CapturedBody) : this(body.value, body.truncated, body.replayable)
    }

    private companion object {
        // Header names that carry credentials. Compared case-insensitively.
        val SENSITIVE_HEADERS = setOf(
            "authorization",
            "proxy-authorization",
            "cookie",
            "set-cookie",
            "x-api-key",
            "x-auth-token",
            "x-csrf-token",
            "x-xsrf-token",
        )

        // Substrings used to detect sensitive query / form-field names.
        val SENSITIVE_KEY_HINTS = listOf(
            "token", "password", "secret", "apikey", "api_key",
            "authorization", "cookie", "credential",
        )

        fun redactHeader(name: String, value: String): String {
            return if (name.lowercase() in SENSITIVE_HEADERS) "[REDACTED]" else value
        }

        fun redactValue(key: String, value: String): String {
            val lower = key.lowercase()
            return if (SENSITIVE_KEY_HINTS.any { lower.contains(it) }) "[REDACTED]" else value
        }

        /** Content types that stay open (SSE, NDJSON, …): reading them ahead would block the call. */
        val STREAMING_TYPE_HINTS = listOf("event-stream", "ndjson", "x-mixed-replace", "stream+json")

        /**
         * [body] as the desktop gets it. One-shot / duplex bodies would be
         * consumed before the real send and unknown-length ones may never
         * end, so they're not read; the rest is written through a sink that
         * keeps only the first bytes the caps need.
         */
        fun captureRequestBody(body: okhttp3.RequestBody?): Captured {
            if (body == null) return Captured(CapturedBody.NONE)
            return try {
                if (body is okhttp3.MultipartBody) multipart(body) else Captured(capture(body))
            } catch (_: Exception) {
                Captured(CapturedBody.placeholder(-1))
            }
        }

        private fun capture(body: okhttp3.RequestBody): CapturedBody {
            val length = body.contentLength()
            val type = body.contentType()?.toString()
            if (body.isOneShot() || body.isDuplex() || length < 0) return CapturedBody.placeholder(length)
            val textType = !type.isNullOrEmpty() && CapturedBody.isText(type)
            if (!textType && length > CapturedBody.MAX_BINARY_BYTES) return CapturedBody.placeholder(length)
            val sink = PrefixSink(keepFor(type))
            sink.buffer().use { body.writeTo(it) }
            return CapturedBody.of(sink.kept.readByteArray(), sink.total, type)
        }

        /** Form fields as text, files by name and size; never the exact bytes, so not replayable. */
        private fun multipart(body: okhttp3.MultipartBody): Captured {
            val result = mutableMapOf<String, Any?>()
            val files = mutableListOf<Map<String, Any?>>()
            for (part in body.parts) {
                val disposition = part.headers?.get("Content-Disposition") ?: ""
                val name = Regex("""name="([^"]+)"""").find(disposition)?.groupValues?.get(1) ?: "unknown"
                val filename = Regex("""filename="([^"]+)"""").find(disposition)?.groupValues?.get(1)
                if (filename != null) {
                    files += mapOf(
                        "key" to name,
                        "filename" to filename,
                        "contentType" to part.body.contentType()?.toString(),
                        "length" to part.body.contentLength(),
                    )
                } else {
                    // Field name may carry a credential — redact value.
                    result[name] = capture(part.body).value?.let { redactValue(name, it) }
                }
            }
            if (files.isNotEmpty()) {
                result["_files"] = files
                result["_contentType"] = "multipart/form-data"
            }
            return Captured(result, truncated = false, replayable = false)
        }

        /**
         * Hands [response] back for the app and reports its body through
         * [report]: read ahead (bounded) when its length is known, else
         * copied as the app reads it, so a slow or endless body never
         * holds the call.
         */
        fun captureResponse(response: Response, report: (CapturedBody) -> Unit): Response {
            val body = response.body
            val type = body.contentType()?.toString()
            val length = body.contentLength()
            val lower = type?.lowercase().orEmpty()
            val captured = try {
                when {
                    length == 0L -> CapturedBody.NONE
                    STREAMING_TYPE_HINTS.any { lower.contains(it) } -> CapturedBody.placeholder(-1)
                    length < 0 -> null
                    lower.isNotEmpty() && !CapturedBody.isText(lower) && length > CapturedBody.MAX_BINARY_BYTES ->
                        CapturedBody.placeholder(length)
                    else -> CapturedBody.of(response.peekBody(minOf(length, keepFor(type))).bytes(), length, type)
                }
            } catch (_: Exception) {
                CapturedBody.placeholder(length)
            }
            if (captured != null) {
                report(captured)
                return response
            }
            return response.newBuilder()
                .body(TeeBody(body) { prefix, total, eof -> report(CapturedBody.of(prefix, total, type, complete = eof)) })
                .build()
        }

        /** Bytes worth keeping of a body of [type]: the text cap, or enough to tell (and show) binary. */
        private fun keepFor(type: String?): Long =
            if (!type.isNullOrEmpty() && CapturedBody.isText(type)) DevConnect.maxBodyBytes.toLong()
            else CapturedBody.keepBytes().toLong()
    }
}

/** Keeps the first [keep] bytes written to it and counts the rest. */
private class PrefixSink(private val keep: Long) : okio.Sink {
    val kept = okio.Buffer()
    var total = 0L
        private set

    override fun write(source: okio.Buffer, byteCount: Long) {
        val take = minOf(byteCount, keep - kept.size).coerceAtLeast(0)
        kept.write(source, take)
        source.skip(byteCount - take)
        total += byteCount
    }

    override fun flush() = Unit
    override fun timeout(): okio.Timeout = okio.Timeout.NONE
    override fun close() = Unit
}

/**
 * [body] for the app, every byte as the server sent it, while the first
 * ones are kept; [done] runs once, at the end of the body or on close.
 */
private class TeeBody(
    private val body: okhttp3.ResponseBody,
    private val done: (ByteArray, Long, Boolean) -> Unit,
) : okhttp3.ResponseBody() {
    private val keep = CapturedBody.keepBytes().toLong()
    private val copy = okio.Buffer()
    private var total = 0L
    private val finished = AtomicBoolean(false)
    private val source = object : okio.ForwardingSource(body.source()) {
        override fun read(sink: okio.Buffer, byteCount: Long): Long {
            val read = try {
                super.read(sink, byteCount)
            } catch (e: java.io.IOException) {
                finish(false)
                throw e
            }
            if (read == -1L) {
                finish(true)
            } else {
                total += read
                val room = keep - copy.size
                if (room > 0) sink.copyTo(copy, sink.size - read, minOf(read, room))
            }
            return read
        }

        override fun close() {
            try {
                super.close()
            } finally {
                finish(false)
            }
        }
    }.buffer()

    override fun contentType() = body.contentType()
    override fun contentLength() = body.contentLength()
    override fun source(): okio.BufferedSource = source

    private fun finish(eof: Boolean) {
        if (finished.compareAndSet(false, true)) done(copy.readByteArray(), total, eof)
    }
}

/** Recent OkHttp calls by request id, so the desktop can replay one. */
internal object OkHttpCalls {
    private val recent = object : LinkedHashMap<String, okhttp3.Call>(64, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, okhttp3.Call>?) =
            size > 200
    }

    @Synchronized
    fun remember(requestId: String, call: okhttp3.Call) {
        recent[requestId] = call
    }

    /**
     * Sends call [requestId] again as an OkHttp clone: the app's own client
     * and interceptors run it (real auth headers, which the capture
     * redacts) and DevConnect records it. False when it's not remembered.
     */
    fun replay(requestId: String): Boolean {
        val call = synchronized(this) { recent[requestId] } ?: return false
        call.clone().enqueue(object : okhttp3.Callback {
            override fun onFailure(call: okhttp3.Call, e: java.io.IOException) {}

            override fun onResponse(call: okhttp3.Call, response: okhttp3.Response) {
                response.close()
            }
        })
        return true
    }
}
