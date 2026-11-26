package com.devconnect.client

import org.json.JSONArray
import org.json.JSONObject

/**
 * What an untrusted session (a desktop on the LAN without pairing, protocol
 * v2 §3) gets of captured traffic: credential headers, and sensitive query
 * parameters and form / JSON body fields, as `[REDACTED]`. Applied as a
 * message leaves, so what was captured earlier is covered too.
 */
internal object Masking {
    private const val MASK = "[REDACTED]"

    private val SENSITIVE_HEADERS = setOf(
        "authorization", "proxy-authorization", "cookie", "set-cookie", "x-api-key", "x-auth-token",
    )

    private val SENSITIVE_KEYS = listOf(
        "token", "password", "passwd", "secret", "apikey", "api_key", "authorization", "cookie", "credential",
    )

    private val FORM = Regex("""[^=&\s]+=[^&\s]*(&[^=&\s]+=[^&\s]*)*""")

    /** [data] (one message as UTF-8) with its network or breakpoint payload masked; other messages as they are. */
    fun mask(data: ByteArray): ByteArray {
        val text = String(data, Charsets.UTF_8)
        if (!text.contains("\"client:network:request_") && !text.contains("\"client:breakpoint:hit\"")) return data
        val message = try {
            JSONObject(text)
        } catch (_: Exception) {
            return data
        }
        val payload = message.optJSONObject("payload") ?: return data
        when (message.optString("type")) {
            "client:network:request_start", "client:network:request_complete" -> {
                maskExchange(payload, "url", "requestHeaders", "requestBody")
                maskHeaders(payload.optJSONObject("responseHeaders"))
                maskBody(payload, "responseBody")
            }
            "client:breakpoint:hit" -> {
                payload.optJSONObject("request")?.let { maskExchange(it, "url", "headers", "body") }
                payload.optJSONObject("response")?.let {
                    maskHeaders(it.optJSONObject("headers"))
                    maskBody(it, "body")
                }
            }
            else -> return data
        }
        return message.toString().toByteArray(Charsets.UTF_8)
    }

    private fun maskExchange(target: JSONObject, urlKey: String, headersKey: String, bodyKey: String) {
        target.optString(urlKey).takeIf { it.isNotEmpty() }?.let { target.put(urlKey, maskUrl(it)) }
        maskHeaders(target.optJSONObject(headersKey))
        maskBody(target, bodyKey)
    }

    private fun maskHeaders(headers: JSONObject?) {
        headers ?: return
        for (name in headers.keys().asSequence().toList()) {
            if (name.lowercase() in SENSITIVE_HEADERS) headers.put(name, MASK)
        }
    }

    fun maskUrl(url: String): String {
        val query = url.indexOf('?')
        if (query < 0) return url
        val fragment = url.indexOf('#', query).let { if (it < 0) url.length else it }
        return url.substring(0, query + 1) + maskForm(url.substring(query + 1, fragment)) + url.substring(fragment)
    }

    private fun maskBody(target: JSONObject, key: String) {
        when (val body = target.opt(key)) {
            is JSONObject, is JSONArray -> maskJson(body)
            is String -> target.put(key, maskText(body))
        }
    }

    private fun maskText(text: String): String {
        val trimmed = text.trim()
        if (trimmed.startsWith("{") || trimmed.startsWith("[")) {
            runCatching { JSONObject(trimmed) }.getOrNull()?.let { return maskJson(it).toString() }
            runCatching { JSONArray(trimmed) }.getOrNull()?.let { return maskJson(it).toString() }
        }
        return if (FORM.matches(trimmed)) maskForm(trimmed) else text
    }

    private fun maskJson(value: Any): Any {
        when (value) {
            is JSONObject -> for (name in value.keys().asSequence().toList()) {
                val child = value.opt(name)
                when {
                    isSensitive(name) && child != JSONObject.NULL -> value.put(name, MASK)
                    child is JSONObject || child is JSONArray -> maskJson(child)
                }
            }
            is JSONArray -> for (i in 0 until value.length()) {
                val child = value.opt(i)
                if (child is JSONObject || child is JSONArray) maskJson(child)
            }
        }
        return value
    }

    private fun maskForm(form: String): String = form.split('&').joinToString("&") { pair ->
        val name = pair.substringBefore('=')
        val decoded = runCatching { java.net.URLDecoder.decode(name, "UTF-8") }.getOrDefault(name)
        if (pair.contains('=') && isSensitive(decoded)) "$name=$MASK" else pair
    }

    private fun isSensitive(key: String): Boolean {
        val lower = key.lowercase()
        return SENSITIVE_KEYS.any { lower.contains(it) }
    }
}
