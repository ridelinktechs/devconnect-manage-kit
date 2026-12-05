package com.devconnect.core

import org.json.JSONArray
import org.json.JSONObject

/** Keys whose values must be redacted before they leave the device.
 *  Matches `Authorization`, `Cookie`, `password`, `token`, `secret`,
 *  etc. by substring (case-insensitive) — same heuristic the desktop
 *  side uses. */
private val sensitiveKeyPatterns = listOf(
    "token", "password", "secret", "apikey", "api_key",
    "authorization", "cookie", "set-cookie", "credential"
)

internal fun redactSensitiveValue(key: String, value: Any?): Any? {
    if (value == null) return null
    val lower = key.lowercase()
    if (sensitiveKeyPatterns.any { lower.contains(it) }) {
        return "[REDACTED]"
    }
    return value
}

/** Base64 without line breaks: java.util's (API 26+, and the JVM tests), else Android's. */
@android.annotation.SuppressLint("NewApi")
internal fun base64(bytes: ByteArray): String = try {
    java.util.Base64.getEncoder().encodeToString(bytes)
} catch (_: NoClassDefFoundError) {
    android.util.Base64.encodeToString(bytes, android.util.Base64.NO_WRAP)
}

internal fun buildPayload(block: JSONObject.() -> Unit): JSONObject {
    return JSONObject().apply(block)
}

/**
 * [v] as a value [JSONObject.put] writes as JSON: maps, lists and arrays
 * converted at any depth, a Kotlin data class as an object of its
 * properties, anything else as its toString(). Android's org.json `wrap`
 * gives null for any object outside java.* (a `StateFlow<UiState>` showed
 * `{"uiState":null}`) while the org.json jar the JVM tests run on turns
 * beans into objects, so this never leaves app objects to `wrap`.
 */
internal fun jsonValue(v: Any?): Any = jsonValue(v, 0)

private const val MAX_JSON_DEPTH = 12

private fun jsonValue(v: Any?, depth: Int): Any = when {
    v == null -> JSONObject.NULL
    v is JSONObject || v is JSONArray || v === JSONObject.NULL || v is String || v is Boolean -> v
    v is Double && !v.isFinite() || v is Float && !v.isFinite() -> v.toString()
    v is Number -> v
    v is Char || v is CharSequence -> v.toString()
    v is Enum<*> -> v.name
    depth >= MAX_JSON_DEPTH -> v.toString()
    v is Map<*, *> -> JSONObject().apply { for ((key, value) in v) put(key.toString(), jsonValue(value, depth + 1)) }
    v is Iterable<*> -> JSONArray().apply { for (item in v) put(jsonValue(item, depth + 1)) }
    v.javaClass.isArray -> JSONArray().apply {
        for (i in 0 until java.lang.reflect.Array.getLength(v)) put(jsonValue(java.lang.reflect.Array.get(v, i), depth + 1))
    }
    isDataClass(v) -> JSONObject().apply {
        for (field in v.javaClass.declaredFields) {
            if (java.lang.reflect.Modifier.isStatic(field.modifiers) || field.isSynthetic) continue
            runCatching {
                field.isAccessible = true
                put(field.name, jsonValue(field.get(v), depth + 1))
            }
        }
    }
    else -> v.toString()
}

/** A Kotlin data class: it has `component1()` and `copy`, which nothing else declares together. */
private fun isDataClass(v: Any): Boolean = v.javaClass.methods.let { methods ->
    methods.any { it.name == "component1" && it.parameterCount == 0 } && methods.any { it.name == "copy" }
}

/**
 * Recursively convert a `Map<String, Any?>` (and any nested
 * `List<*>` / `Map<*, *>` values) to a [JSONObject] so the JSON
 * encoder carries structured header values through to the desktop
 * inspector — instead of coercing everything via `toString()` and
 * producing literal `"[object Object]"` once it round-trips back
 * through WS.
 *
 * Non-collection values are passed through to [JSONObject.put]
 * which already accepts the JSON-encodable primitives.
 */
internal fun headersToJson(headers: Map<String, Any?>): JSONObject {
    val obj = JSONObject()
    for ((k, v) in headers) {
        obj.put(k, encodeHeaderValue(v))
    }
    return obj
}

private fun encodeHeaderValue(v: Any?): Any = when (v) {
    null -> JSONObject.NULL
    is List<*> -> org.json.JSONArray().also { arr ->
        for (item in v) arr.put(encodeHeaderValue(item))
    }
    is Map<*, *> -> {
        val nested = JSONObject()
        for ((nk, nv) in v) nested.put(nk.toString(), encodeHeaderValue(nv))
        nested
    }
    is Number, is Boolean, is String -> v
    else -> v.toString()
}

internal fun jsonObjectToMap(json: JSONObject): Map<String, Any> {
    val map = mutableMapOf<String, Any>()
    for (key in json.keys()) {
        jsonToKotlin(json.opt(key))?.let { map[key] = it }
    }
    return map
}

/**
 * An org.json value as plain Kotlin: maps, lists, and `null` for
 * [JSONObject.NULL] at any depth. [jsonObjectToMap] leaves a null member
 * out, since its map can't hold one; reading that key still gives null.
 */
internal fun jsonToKotlin(value: Any?): Any? = when (value) {
    null, JSONObject.NULL -> null
    is JSONObject -> jsonObjectToMap(value)
    is org.json.JSONArray -> List(value.length()) { jsonToKotlin(value.opt(it)) }
    else -> value
}
