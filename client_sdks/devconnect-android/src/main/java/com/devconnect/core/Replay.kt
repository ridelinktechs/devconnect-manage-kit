package com.devconnect.core

import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.util.UUID

/** `server:network:replay {requestId, method, url, headers, body, edited}` (protocol v2 §8). */
internal object Replay {
    /** The last 1000 request ids whose body the desktop only got a cut or a placeholder of. */
    private val unreplayable = object : LinkedHashMap<String, Boolean>() {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, Boolean>?) = size > 1000
    }

    fun markUnreplayable(requestId: String) = synchronized(unreplayable) { unreplayable[requestId] = true }

    private fun isUnreplayable(requestId: String) = synchronized(unreplayable) { unreplayable.containsKey(requestId) }

    /**
     * Sends the request again: through the app's OkHttp client while the
     * call is remembered, else directly from the payload. Null once it's on
     * its way, else why it can't be (`body_unavailable`, `error: …`).
     */
    fun run(p: JSONObject): String? {
        val requestId = p.optString("requestId")
        val edited = p.optBoolean("edited", false)
        val viaOkHttp = try {
            requestId.takeIf { it.isNotEmpty() }
                ?.let { com.devconnect.interceptors.OkHttpCalls.replay(it, if (edited) p else null) }
        } catch (_: LinkageError) {
            null // the app doesn't ship OkHttp
        }
        when (viaOkHttp) {
            true -> return null
            false -> return "body_unavailable"
            null -> Unit
        }
        // Only the desktop's copy is left: it must be the real body, unless the desktop edited it.
        val body = p.opt("body")
        if (CapturedBody.isPlaceholder(body) || (!edited && isUnreplayable(requestId))) return "body_unavailable"
        val url = p.optString("url")
        if (!url.startsWith("http://") && !url.startsWith("https://")) return "error: invalid url"
        sendDirect(requestId, p.optString("method", "GET").uppercase(), url, p.optJSONObject("headers"), body)
        return null
    }

    /** Sends the request over HttpURLConnection and reports it like a captured one, with `replayOf`. */
    private fun sendDirect(replayOf: String, method: String, url: String, headerJson: JSONObject?, body: Any?) {
        val requestId = UUID.randomUUID().toString()
        // A value the capture masked was never the real one: leave the header out.
        val headers = headerJson?.keys()?.asSequence().orEmpty()
            .filter { !it.equals("content-length", ignoreCase = true) && headerJson?.optString(it) != "[REDACTED]" }
            .associateWith { headerJson!!.optString(it) }
        val text = body?.takeIf { it != JSONObject.NULL && method != "GET" && method != "HEAD" }?.toString()
        val startTime = System.currentTimeMillis()
        Reports.reportNetworkStart(requestId, method, url, headers, text, bodyReplayable = true, replayOf = replayOf)
        var status = 0
        var responseHeaders: Map<String, Any?>? = null
        var captured = CapturedBody.NONE
        var error: String? = null
        try {
            val conn = URL(url).openConnection() as HttpURLConnection
            conn.requestMethod = method
            headers.forEach(conn::setRequestProperty)
            if (text != null) {
                conn.doOutput = true
                conn.outputStream.use { it.write(text.toByteArray()) }
            }
            status = conn.responseCode
            responseHeaders = conn.headerFields.orEmpty().entries
                .filter { it.key != null }
                .associate { (k, v) -> k!! to (if (v.size == 1) v[0] else v.toList()) }
            val stream = if (status >= 400) conn.errorStream else conn.inputStream
            stream?.use { input ->
                val keep = CapturedBody.keepBytes()
                val prefix = java.io.ByteArrayOutputStream()
                val buffer = ByteArray(8 * 1024)
                var total = 0L
                while (true) {
                    val n = input.read(buffer)
                    if (n == -1) break
                    if (prefix.size() < keep) prefix.write(buffer, 0, minOf(n, keep - prefix.size()))
                    total += n
                }
                captured = CapturedBody.of(prefix.toByteArray(), total, conn.contentType)
            }
            conn.disconnect()
        } catch (e: Exception) {
            error = e.message ?: e.toString()
        }
        Reports.reportNetworkComplete(
            requestId, method, url, status, startTime, headers, responseHeaders, text, captured.value, error,
            bodyReplayable = true, bodyTruncated = captured.truncated, replayOf = replayOf,
        )
    }
}
