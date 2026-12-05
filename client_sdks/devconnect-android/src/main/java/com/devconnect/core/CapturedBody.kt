package com.devconnect.core

import com.devconnect.DevConnect
import java.nio.ByteBuffer
import java.nio.charset.CharacterCodingException
import java.nio.charset.CodingErrorAction

/**
 * A request or response body as the desktop gets it (protocol §6): text up to
 * [DevConnect.maxBodyBytes] (cut past it), other bytes up to 1 MB as a `data:`
 * URL, anything bigger as `"<N bytes>"`.
 */
internal class CapturedBody private constructor(
    /** What to send; null when there is no body. */
    val value: String?,
    /** The text was cut to the cap. */
    val truncated: Boolean,
    /** [value] is exactly the original bytes, so the desktop can send it again. */
    val replayable: Boolean,
) {
    companion object {
        const val MAX_BINARY_BYTES = 1_048_576

        private val TEXT_TYPE_HINTS = listOf("text/", "json", "xml", "javascript", "x-www-form-urlencoded", "graphql")

        val NONE = CapturedBody(null, truncated = false, replayable = true)

        /** How much of a body read as it streams to keep: enough for either cap. */
        fun keepBytes(): Int = maxOf(DevConnect.maxBodyBytes, MAX_BINARY_BYTES)

        /** A body that isn't read: `"<N bytes>"`, or `"<stream>"` when its length is unknown. */
        fun placeholder(length: Long) =
            CapturedBody(if (length >= 0) "<$length bytes>" else "<stream>", truncated = false, replayable = false)

        /** True for the placeholders above and `data:` URLs: bodies the desktop never had as text. */
        fun isPlaceholder(body: Any?): Boolean =
            body is String && (body.startsWith("data:") || body == "<stream>" || PLACEHOLDER.matches(body))

        private val PLACEHOLDER = Regex("<\\d+ bytes>")

        /**
         * [prefix] holds the body's first bytes (all of them when it fits the
         * caps), [total] its whole length; [complete] is false when the reader
         * stopped before the end, so the bytes seen aren't the whole body.
         */
        fun of(prefix: ByteArray, total: Long, contentType: String?, complete: Boolean = true): CapturedBody {
            if (total <= 0L && complete) return NONE
            val type = contentType?.lowercase().orEmpty()
            val max = DevConnect.maxBodyBytes
            if (isText(type, prefix)) {
                val whole = complete && total <= max && prefix.size.toLong() == total
                val bytes = if (whole) prefix else prefix.copyOf(minOf(prefix.size, max))
                val exact = whole && decodesExactly(bytes)
                val text = String(bytes, Charsets.UTF_8).let { if (whole) it else it.trimEnd('\uFFFD') }
                return CapturedBody(text, truncated = !whole, replayable = exact)
            }
            if (complete && total <= MAX_BINARY_BYTES && prefix.size.toLong() == total) {
                val mime = type.substringBefore(';').trim().ifEmpty { "application/octet-stream" }
                return CapturedBody("data:$mime;base64,${base64(prefix)}", truncated = false, replayable = false)
            }
            return placeholder(total)
        }

        /** Text by content type; without one, bytes that decode as UTF-8 (a cut may leave 3 dangling). */
        fun isText(contentType: String?, sample: ByteArray = ByteArray(0)): Boolean {
            val type = contentType?.lowercase().orEmpty()
            if (type.isNotEmpty()) return TEXT_TYPE_HINTS.any { type.contains(it) }
            val head = sample.copyOf(minOf(sample.size, 4096))
            return (0..minOf(3, head.size)).any { decodesExactly(head.copyOf(head.size - it)) }
        }

        private fun decodesExactly(bytes: ByteArray): Boolean = try {
            Charsets.UTF_8.newDecoder()
                .onMalformedInput(CodingErrorAction.REPORT)
                .onUnmappableCharacter(CodingErrorAction.REPORT)
                .decode(ByteBuffer.wrap(bytes))
            true
        } catch (_: CharacterCodingException) {
            false
        }
    }
}
