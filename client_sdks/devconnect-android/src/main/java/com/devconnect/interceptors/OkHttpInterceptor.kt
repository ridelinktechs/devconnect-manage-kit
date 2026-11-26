package com.devconnect.interceptors

import com.devconnect.DevConnect
import okhttp3.Response
import com.devconnect.core.CapturedBody
import com.devconnect.core.Reports
import com.devconnect.core.headersToJson
import com.devconnect.core.jsonValue
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.MediaType.Companion.toMediaTypeOrNull
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.ResponseBody.Companion.toResponseBody
import okio.buffer
import org.json.JSONObject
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
        // A clone the desktop asked to replay carries the request to send instead (edited) and its origin.
        val replay = OkHttpCalls.take(chain.call())
        var request = replay?.request ?: chain.request()
        OkHttpCalls.remember(requestId, chain.call())
        val startTime = System.currentTimeMillis()

        // Extract request info
        var method = request.method.uppercase()
        var url = request.url.toString()

        // As sent: a desktop without pairing gets credentials masked as they leave (protocol v2 §3).
        var reqHeaders = request.headers.toMap()

        var requestBody = captureRequestBody(request.body)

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
            replayOf = replay?.requestOf,
        )

        // Log special requests
        tag?.let { DevConnect.log("$it request: $method $url", it) }

        // Execute the request
        return try {
            // Desktop-set throttling; failing here reports like a real failure.
            DevConnect.applyNetworkConditions()

            Breakpoints.rule(method, url, "request")?.let { rule ->
                val resume = Breakpoints.pause(rule, "request", requestId, describe(request, requestBody), null)
                if (resume?.optString("action") == "abort") throw java.io.IOException(Breakpoints.ABORT_MESSAGE)
                resume?.optJSONObject("request")?.let { edits ->
                    request = withEdits(request, edits, bodyEditable = requestBody.replayable)
                    method = request.method.uppercase()
                    url = request.url.toString()
                    reqHeaders = request.headers.toMap()
                    requestBody = captureRequestBody(request.body)
                }
            }

            var response = chain.proceed(request)
            Breakpoints.rule(method, url, "response")?.let { rule ->
                response = pauseAtResponse(rule, requestId, describe(request, requestBody), response)
            }

            val resHeaders = response.headers.toMap()
            val status = response.code
            captureResponse(response) { body ->
                Reports.reportNetworkComplete(
                    requestId = requestId,
                    method = method,
                    url = url,
                    statusCode = status,
                    startTime = startTime,
                    requestHeaders = reqHeaders,
                    responseHeaders = resHeaders,
                    requestBody = requestBody.value,
                    responseBody = body.value,
                    error = null,
                    bodyReplayable = requestBody.replayable,
                    bodyTruncated = requestBody.truncated || body.truncated,
                    replayOf = replay?.requestOf,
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
                replayOf = replay?.requestOf,
            )
            throw e
        }
    }

    /** The request as a breakpoint hit shows it: `{method, url, headers, body}`. */
    private fun describe(request: okhttp3.Request, body: Captured) = JSONObject()
        .put("method", request.method)
        .put("url", request.url.toString())
        .put("headers", headersToJson(request.headers.toMap()))
        .put("body", body.value?.let(::jsonValue) ?: JSONObject.NULL)

    /** Holds [response] at a response breakpoint: abort fails the call, edits replace status, headers and (text) body. */
    private fun pauseAtResponse(
        rule: Breakpoints.Rule,
        requestId: String,
        request: JSONObject,
        response: Response,
    ): Response {
        val type = response.body.contentType()
        val keep = keepFor(type?.toString())
        val bytes = response.peekBody(keep).bytes()
        val length = response.body.contentLength()
        val total = when {
            length >= 0 -> length
            bytes.size < keep -> bytes.size.toLong()
            else -> bytes.size + 1L // more than we read
        }
        val captured = CapturedBody.of(bytes, total, type?.toString())
        val shown = JSONObject()
            .put("status", response.code)
            .put("headers", headersToJson(response.headers.toMap()))
            .put("body", captured.value ?: JSONObject.NULL)
        val resume = Breakpoints.pause(rule, "response", requestId, request, shown)
        if (resume?.optString("action") == "abort") {
            response.close()
            throw java.io.IOException(Breakpoints.ABORT_MESSAGE)
        }
        val edits = resume?.optJSONObject("response") ?: return response
        val headers = edits.optJSONObject("headers")?.let(::headersOf) ?: response.headers
        // A cut or placeholder body can't be edited: the original bytes go.
        val text = (edits.opt("body") as? String)?.takeIf { captured.replayable && !CapturedBody.isPlaceholder(it) }
        val body = if (text == null) {
            response.body
        } else {
            response.close()
            text.toResponseBody(headers["Content-Type"]?.toMediaTypeOrNull() ?: type)
        }
        return response.newBuilder()
            .code(edits.optInt("status", response.code))
            .headers(headers)
            .body(body)
            .build()
    }

    /** A captured body: its value for the desktop (text, a placeholder or a multipart map) and the §6 flags. */
    private class Captured(val value: Any?, val truncated: Boolean, val replayable: Boolean) {
        constructor(body: CapturedBody) : this(body.value, body.truncated, body.replayable)
    }

    private companion object {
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
                    result[name] = capture(part.body).value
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

/** The last 100 OkHttp calls by request id, so the desktop can send one again (protocol v2 §8). */
internal object OkHttpCalls {
    /** A clone the desktop asked for: the request it replays, and what to send instead, if edited. */
    class Replay(val requestOf: String, val request: okhttp3.Request?)

    private val recent = object : LinkedHashMap<String, okhttp3.Call>(64, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, okhttp3.Call>?) = size > 100
    }
    private val pending = java.util.WeakHashMap<okhttp3.Call, Replay>()

    @Synchronized
    fun remember(requestId: String, call: okhttp3.Call) {
        recent[requestId] = call
    }

    /** The replay [call] stands for, handed to the interceptor once. */
    @Synchronized
    fun take(call: okhttp3.Call): Replay? = pending.remove(call)

    /**
     * Sends call [requestId] again as an OkHttp clone, so the app's own
     * client and interceptors run it and DevConnect records it with
     * `replayOf`: as it was, or with [edits] (`{method, url, headers, body}`).
     * Null when the call isn't remembered; false when its body was one-shot
     * and nothing replaces it.
     */
    fun replay(requestId: String, edits: JSONObject?): Boolean? {
        val call = synchronized(this) { recent[requestId] } ?: return null
        val original = call.request()
        if (edits == null && original.body?.isOneShot() == true) return false
        val clone = call.clone()
        synchronized(this) { pending[clone] = Replay(requestId, edits?.let { withEdits(original, it, bodyEditable = true) }) }
        clone.enqueue(object : okhttp3.Callback {
            override fun onFailure(call: okhttp3.Call, e: java.io.IOException) {}

            override fun onResponse(call: okhttp3.Call, response: okhttp3.Response) {
                response.close()
            }
        })
        return true
    }
}

/**
 * [original] with the desktop's edits (`{method, url, headers, body}`); the
 * body is replaced only when it's [bodyEditable] text, else the original
 * bytes go.
 */
internal fun withEdits(original: okhttp3.Request, edits: JSONObject, bodyEditable: Boolean): okhttp3.Request {
    val method = edits.optString("method").ifEmpty { original.method }.uppercase()
    val url = edits.optString("url").ifEmpty { null }?.toHttpUrlOrNull() ?: original.url
    val headers = edits.optJSONObject("headers")?.let(::headersOf) ?: original.headers
    val type = headers["Content-Type"]?.toMediaTypeOrNull() ?: original.body?.contentType()
    val text = when (val body = edits.opt("body")) {
        is String -> body
        is JSONObject, is org.json.JSONArray -> body.toString()
        else -> null
    }?.takeIf { bodyEditable && !CapturedBody.isPlaceholder(it) }
    val body = when {
        method == "GET" || method == "HEAD" -> null
        text != null -> text.toRequestBody(type)
        else -> original.body ?: ByteArray(0).toRequestBody(type)
    }
    return original.newBuilder().url(url).headers(headers).method(method, body).build()
}

/** Headers from the desktop's `{name: value}` (or `{name: [values]}`); Content-Length is left to OkHttp. */
private fun headersOf(json: JSONObject): okhttp3.Headers = okhttp3.Headers.Builder().apply {
    for (name in json.keys()) {
        if (name.equals("content-length", ignoreCase = true)) continue
        when (val value = json.opt(name)) {
            is org.json.JSONArray -> for (i in 0 until value.length()) addUnsafeNonAscii(name, value.optString(i))
            null, JSONObject.NULL -> Unit
            else -> addUnsafeNonAscii(name, value.toString())
        }
    }
}.build()
