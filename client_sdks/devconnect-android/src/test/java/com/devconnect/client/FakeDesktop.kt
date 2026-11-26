package com.devconnect.client

import org.json.JSONArray
import org.json.JSONObject
import java.io.Closeable
import java.io.DataInputStream
import java.io.OutputStream
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.ServerSocket
import java.net.Socket
import java.security.MessageDigest
import java.util.Base64
import java.util.UUID
import javax.crypto.Mac
import javax.crypto.spec.SecretKeySpec

/**
 * A desktop on a loopback port speaking protocol v2 to one client at a time:
 * upgrade, hello, handshake ack (with a pairing proof for [pairingCode]),
 * then frames both ways.
 */
class FakeDesktop(
    val machineId: String = "machine-" + UUID.randomUUID(),
    private val pairingCode: String? = null,
    private val capabilities: List<String> = emptyList(),
    private val heartbeatMs: Int? = null,
    receiveBufferSize: Int? = null,
) : Closeable {
    private val server = ServerSocket().apply {
        receiveBufferSize?.let { this.receiveBufferSize = it }
        bind(InetSocketAddress(InetAddress.getLoopbackAddress(), 0), 50)
    }
    val port: Int get() = server.localPort

    private lateinit var socket: Socket
    private lateinit var input: DataInputStream
    private lateinit var output: OutputStream

    /**
     * Accepts the next connection and runs the handshake; returns the client's
     * `client:handshake`, or null when the client closed after the hello.
     */
    fun accept(proof: (nonce: String) -> String? = ::proofFor): JSONObject? {
        socket = server.accept()
        socket.soTimeout = 10_000
        input = DataInputStream(socket.getInputStream())
        output = socket.getOutputStream()
        upgrade()
        push(message("server:hello", JSONObject().apply {
            put("version", "2.0.0")
            put("machineId", machineId)
            heartbeatMs?.let { put("heartbeatMs", it) }
            put("capabilities", JSONArray(capabilities))
        }))
        val handshake = try {
            next("client:handshake")
        } catch (_: java.io.IOException) {
            return null
        }
        val ack = JSONObject().put("sessionId", "s").put("deviceId", handshake.getJSONObject("payload")
            .getJSONObject("deviceInfo").getString("deviceId"))
        proof(handshake.getJSONObject("payload").getString("nonce"))?.let { ack.put("pairingProof", it) }
        heartbeatMs?.let { ack.put("heartbeatMs", it) }
        push(message("server:handshake_ack", ack))
        return handshake
    }

    fun proofFor(nonce: String): String? = pairingCode?.let { hmac(it, "$nonce:$machineId") }

    /** Sends [json] as one unmasked text frame. */
    fun push(json: JSONObject) = push(json.toString())

    fun push(text: String) {
        val data = text.toByteArray()
        output.write(0x81)
        when {
            data.size < 126 -> output.write(data.size)
            data.size <= 0xFFFF -> {
                output.write(126)
                output.write(data.size shr 8)
                output.write(data.size and 0xFF)
            }
            else -> {
                output.write(127)
                for (i in 7 downTo 0) output.write(((data.size.toLong() shr (8 * i)) and 0xFF).toInt())
            }
        }
        output.write(data)
        output.flush()
    }

    fun message(type: String, payload: JSONObject, id: String = UUID.randomUUID().toString()): JSONObject =
        JSONObject().put("id", id).put("type", type).put("deviceId", "server").put("timestamp", 0).put("payload", payload)

    /** The next text message from the client, whatever its type. */
    fun next(): JSONObject = JSONObject(readFrame())

    /** The next message of [type], skipping others. */
    fun next(type: String): JSONObject {
        while (true) {
            val message = next()
            if (message.optString("type") == type) return message
        }
    }

    /** Reads one masked client frame (RFC 6455 §5.2), answering nothing. */
    fun readFrame(): String {
        while (true) {
            val opcode = input.readUnsignedByte() and 0x0F
            val length = when (val len = input.readUnsignedByte() and 0x7F) {
                126 -> input.readUnsignedShort()
                127 -> input.readLong().toInt()
                else -> len
            }
            val mask = ByteArray(4).also { input.readFully(it) }
            val data = ByteArray(length).also { input.readFully(it) }
            for (i in data.indices) data[i] = (data[i].toInt() xor mask[i % 4].toInt()).toByte()
            if (opcode == 0x1) return String(data, Charsets.UTF_8)
        }
    }

    /** True when the client closes the connection without sending another text message. */
    fun closesWithoutSending(): Boolean = try {
        readFrame()
        false
    } catch (_: java.io.IOException) {
        true
    }

    /** True when nothing comes from the client for [ms]. */
    fun quietFor(ms: Int): Boolean {
        socket.soTimeout = ms
        return try {
            readFrame()
            false
        } catch (_: java.net.SocketTimeoutException) {
            true
        } finally {
            socket.soTimeout = 10_000
        }
    }

    fun dropConnection() = runCatching { socket.close() }

    override fun close() {
        runCatching { socket.close() }
        server.close()
    }

    private fun upgrade() {
        var key = ""
        while (true) {
            val line = buildString {
                while (true) {
                    val c = input.readUnsignedByte()
                    if (c == '\n'.code) break
                    append(c.toChar())
                }
            }.trim()
            if (line.isEmpty()) break
            if (line.startsWith("Sec-WebSocket-Key:")) key = line.substringAfter(':').trim()
        }
        val sha1 = MessageDigest.getInstance("SHA-1").digest((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").toByteArray())
        output.write(
            ("HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n" +
                "Sec-WebSocket-Accept: ${Base64.getEncoder().encodeToString(sha1)}\r\n\r\n").toByteArray()
        )
        output.flush()
    }

    companion object {
        fun hmac(key: String, message: String): String {
            val mac = Mac.getInstance("HmacSHA256")
            mac.init(SecretKeySpec(key.toByteArray(), "HmacSHA256"))
            return mac.doFinal(message.toByteArray()).joinToString("") { "%02x".format(it) }
        }
    }
}
