package com.devconnect.client

import com.devconnect.BuildConfig
import com.devconnect.core.base64
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancelChildren
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import org.json.JSONArray
import org.json.JSONObject
import java.io.BufferedInputStream
import java.io.ByteArrayOutputStream
import java.io.EOFException
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.net.InetSocketAddress
import java.net.Socket
import java.security.MessageDigest
import java.security.SecureRandom
import java.util.Collections
import java.util.UUID
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/**
 * The socket to the desktop, protocol v2: hello → handshake → ack (with the
 * pairing check), then the outbox goes out, big messages in acked chunks.
 * The outbox outlives connections. One loop connects and reads, one writer
 * thread writes, so a desktop that stops reading parks only the writer.
 * Raw sockets, so the SDK needs no WebSocket dependency.
 */
class WebSocketClient(
    host: String?,
    private val port: Int,
    private val deviceId: String,
    private val appName: String,
    private val appVersion: String,
    private val versionCode: String? = null,
    private val pairingCode: String? = null,
    /**
     * Finds the desktop when no host was given: gets the `host|machineId`
     * pairs to skip and whether a full search (beacon, subnet scan) is due.
     */
    private val discover: ((Set<String>, Boolean) -> String?)? = null,
) {
    /** A command from a trusted session (type, whole message), on the reading thread. */
    var onServerMessage: ((String, JSONObject) -> Unit)? = null

    /** The session came up (handshake acked, pairing checked) on this host, with the desktop's machineId. */
    var onConnected: ((String, String?) -> Unit)? = null

    /** Fired when the connection to the desktop is lost or [disconnect] closes it. */
    var onDisconnected: (() -> Unit)? = null

    /** A session is up: the desktop acked the handshake (and passed the pairing check). */
    @Volatile var isConnected = false
        private set

    /** The id the desktop gave this device (protocol v2 §1); null until acked. */
    @Volatile internal var effectiveDeviceId: String? = null
        private set

    @Volatile private var closed = false
    private val scope = CoroutineScope(Dispatchers.IO + SupervisorJob())
    private var loop: Job? = null
    private val explicitHost = host
    private var lastGoodHost = host
    private var lastDiscovery = 0L

    private val lock = Object()
    private val outbox = Outbox()
    private val control = ArrayDeque<Frame>()
    @Volatile private var session: Session? = null
    private var writer: Thread? = null
    private val random = SecureRandom()

    private enum class Phase { HELLO, ACK, ESTABLISHED }

    /** One connection: its socket, handshake state and what the desktop announced. */
    private inner class Session(val socket: Socket, val host: String) {
        val output: OutputStream = socket.getOutputStream()
        val nonce = Crypto.nonce()
        val trust = trustFor(host, pairingCode != null)
        @Volatile var phase = Phase.HELLO
        @Volatile var trusted = false
        var machineId: String? = null
        var heartbeatMs = 0
        var capabilities: Set<String> = emptySet()
        @Volatile var chunkId: String? = null
        @Volatile var chunkAck: CountDownLatch? = null

        val rejectionKey get() = "$host|${machineId.orEmpty()}"

        fun close() {
            runCatching { socket.close() }
        }
    }

    private class Frame(val session: Session, val opcode: Int, val data: ByteArray)

    fun connect() {
        if (closed || loop != null) return
        writer = Thread(::writeLoop, "DevConnect-ws-writer").apply {
            isDaemon = true
            start()
        }
        loop = scope.launch {
            var attempt = 0
            while (!closed) {
                val target = try {
                    nextHost()
                } catch (_: Exception) {
                    null
                }
                if (closed) break
                val established = target != null && runSession(target)
                if (closed) break
                if (established) attempt = 0
                onDisconnected?.invoke()
                delay(backoffMs(attempt++))
            }
        }
    }

    /** Queues [message] (one JSON envelope); it goes out in order once a session is up. */
    fun send(message: String) {
        val data = message.toByteArray(Charsets.UTF_8)
        synchronized(lock) {
            outbox.add(data)
            lock.notifyAll()
        }
    }

    /** Waits up to [timeoutMs] for everything queued to go out on the current session; true if it did. */
    internal fun awaitSent(timeoutMs: Long): Boolean {
        val deadline = System.currentTimeMillis() + timeoutMs
        synchronized(lock) {
            while (outbox.size > 0 && isConnected) {
                val left = deadline - System.currentTimeMillis()
                if (left <= 0) return false
                lock.wait(left)
            }
            return outbox.size == 0
        }
    }

    fun disconnect() {
        closed = true
        isConnected = false
        scope.coroutineContext.cancelChildren()
        synchronized(lock) { lock.notifyAll() }
        session?.close()
        onDisconnected?.invoke()
    }

    /** Explicit host; else the last good one between discoveries (at most one a minute). */
    private fun nextHost(): String? {
        val find = discover ?: return explicitHost
        val now = System.nanoTime() / 1_000_000
        if (lastDiscovery != 0L && now - lastDiscovery < DISCOVERY_INTERVAL_MS) {
            return lastGoodHost ?: find(rejected.toSet(), false)
        }
        lastDiscovery = now
        return find(rejected.toSet(), true)?.also { lastGoodHost = it } ?: lastGoodHost
    }

    /** 1 s, 2 s, 4 s … capped at 30 s, each ±20 %. */
    private fun backoffMs(attempt: Int): Long {
        val base = minOf(MAX_RECONNECT_DELAY_MS, 1000L shl minOf(attempt, 5))
        return (base * (0.8 + random.nextDouble() * 0.4)).toLong()
    }

    /** Connects to [host] and reads until the connection ends; true if a session came up. */
    private fun runSession(host: String): Boolean {
        val socket = Socket()
        var current: Session? = null
        try {
            socket.connect(InetSocketAddress(host, port), CONNECT_TIMEOUT_MS)
            socket.tcpNoDelay = true
            // Something that never says hello and acks isn't the desktop.
            socket.soTimeout = HANDSHAKE_TIMEOUT_MS
            val input = BufferedInputStream(socket.getInputStream())
            upgrade(socket, input, host)
            current = Session(socket, host)
            synchronized(lock) { session = current }
            readFrames(current, input)
        } catch (_: Exception) {
            // Refused, timed out, closed: the loop retries with backoff.
        } finally {
            runCatching { socket.close() }
            endSession(current)
        }
        return current?.phase == Phase.ESTABLISHED
    }

    private fun endSession(ended: Session?) {
        synchronized(lock) {
            if (session === ended) session = null
            control.removeAll { it.session === ended }
            isConnected = false
            lock.notifyAll()
        }
        ended?.chunkAck?.countDown()
    }

    /** The HTTP upgrade (RFC 6455 §4), checking Sec-WebSocket-Accept. */
    private fun upgrade(socket: Socket, input: BufferedInputStream, host: String) {
        val key = base64(ByteArray(16).also(random::nextBytes))
        val request = "GET / HTTP/1.1\r\nHost: $host:$port\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n" +
            "Sec-WebSocket-Key: $key\r\nSec-WebSocket-Version: 13\r\n\r\n"
        socket.getOutputStream().apply {
            write(request.toByteArray())
            flush()
        }
        val status = readLine(input) ?: throw IOException("Empty handshake response")
        if (!status.contains("101")) throw IOException("Unexpected handshake response: $status")
        var accept: String? = null
        while (true) {
            val line = readLine(input) ?: break
            if (line.isEmpty()) break
            if (line.startsWith("Sec-WebSocket-Accept:", ignoreCase = true)) accept = line.substringAfter(':').trim()
        }
        val sha1 = MessageDigest.getInstance("SHA-1").digest((key + WEB_SOCKET_MAGIC_GUID).toByteArray())
        if (accept != base64(sha1)) throw IOException("Invalid Sec-WebSocket-Accept")
    }

    private fun readLine(input: InputStream): String? {
        val sb = StringBuilder()
        while (true) {
            val b = input.read()
            if (b == -1) return if (sb.isEmpty()) null else sb.toString().trimEnd('\r')
            if (b == '\n'.code) return sb.toString().trimEnd('\r')
            sb.append(b.toChar())
        }
    }

    /** Reads frames (RFC 6455 §5.2) until close: text to [handle], pings answered. */
    private fun readFrames(s: Session, input: InputStream) {
        val message = ByteArrayOutputStream()
        while (!closed) {
            val b0 = input.read()
            val b1 = input.read()
            if (b0 == -1 || b1 == -1) throw EOFException()
            var length = (b1 and 0x7F).toLong()
            if (length == 126L) {
                length = ((readByte(input) shl 8) or readByte(input)).toLong()
            } else if (length == 127L) {
                length = 0
                repeat(8) { length = (length shl 8) or readByte(input).toLong() }
            }
            val mask = if (b1 and 0x80 != 0) ByteArray(4) { readByte(input).toByte() } else null
            val payload = readPayload(input, length, mask)
            when (val opcode = b0 and 0x0F) {
                0x8 -> return
                0x9 -> queueControl(s, 0xA, payload)
                0x0, 0x1, 0x2 -> {
                    if (opcode != 0x0) message.reset()
                    if (message.size() + payload.size <= MAX_FRAME_BYTES) message.write(payload)
                    if (b0 and 0x80 != 0) {
                        handle(s, message.toString("UTF-8"))
                        message.reset()
                    }
                }
            }
        }
    }

    private fun readByte(input: InputStream): Int = input.read().also { if (it == -1) throw EOFException() }

    /** A frame's payload, unmasked; past [MAX_FRAME_BYTES] read and dropped so the next frame lines up. */
    private fun readPayload(input: InputStream, length: Long, mask: ByteArray?): ByteArray {
        val keep = minOf(length, MAX_FRAME_BYTES.toLong()).toInt()
        val data = ByteArray(keep)
        var read = 0
        while (read < keep) {
            val n = input.read(data, read, keep - read)
            if (n == -1) throw EOFException()
            read += n
        }
        var skip = length - keep
        while (skip > 0) {
            val n = input.skip(skip)
            if (n <= 0) {
                if (input.read() == -1) throw EOFException()
                skip--
            } else {
                skip -= n
            }
        }
        if (mask != null) for (i in data.indices) data[i] = (data[i].toInt() xor mask[i % 4].toInt()).toByte()
        return data
    }

    private fun handle(s: Session, text: String) {
        val json = try {
            JSONObject(text)
        } catch (_: Exception) {
            return
        }
        val type = json.optString("type")
        val payload = json.optJSONObject("payload") ?: JSONObject()
        when (type) {
            "server:hello" -> hello(s, payload)
            "server:handshake_ack" -> acknowledged(s, payload)
            "server:ping" -> if (s.phase == Phase.ESTABLISHED) {
                queueControl(s, envelope("client:pong", JSONObject().put("t", payload.opt("t") ?: System.currentTimeMillis())))
            }
            "server:chunk_ack" -> if (payload.optString("id") == s.chunkId) s.chunkAck?.countDown()
            else -> {
                // hello, handshake_ack, ping and chunk_ack above are all an untrusted session gets.
                if (!type.startsWith("server:") || s.phase != Phase.ESTABLISHED) return
                if (!s.trusted) {
                    val correlationId = json.optString("correlationId").ifEmpty { json.optString("id") }
                    val reply = JSONObject().put("command", type).put("reason", "not_paired")
                    queueControl(s, envelope("client:command_rejected", reply, correlationId.ifEmpty { null }))
                    return
                }
                try {
                    onServerMessage?.invoke(type, json)
                } catch (_: Exception) {
                    // A failing command must not end the session.
                }
            }
        }
    }

    private fun hello(s: Session, payload: JSONObject) {
        if (s.phase != Phase.HELLO) return
        s.machineId = payload.optString("machineId").ifEmpty { null }
        s.heartbeatMs = payload.optInt("heartbeatMs", 0).coerceAtLeast(0)
        s.capabilities = payload.optJSONArray("capabilities")
            ?.let { list -> (0 until list.length()).map { list.optString(it) }.toSet() }
            .orEmpty()
        if (s.rejectionKey in rejected) {
            s.close()
            return
        }
        s.phase = Phase.ACK
        val handshake = JSONObject()
            .put("deviceInfo", JSONObject().apply {
                put("deviceId", deviceId)
                put("deviceName", deviceName())
                put("platform", "android")
                put("osVersion", "Android ${android.os.Build.VERSION.RELEASE.orEmpty()}".trim())
                put("appName", appName)
                put("appVersion", appVersion)
                if (versionCode != null) put("versionCode", versionCode)
                put("sdkVersion", BuildConfig.SDK_VERSION)
            })
            .put("nonce", s.nonce)
            .put("capabilities", JSONArray(CAPABILITIES))
            .put("trust", s.trust)
        queueControl(s, envelope("client:handshake", handshake))
    }

    private fun acknowledged(s: Session, payload: JSONObject) {
        if (s.phase != Phase.ACK) return
        payload.optInt("heartbeatMs", 0).takeIf { it > 0 }?.let { s.heartbeatMs = it }
        if (pairingCode != null) {
            val expected = Crypto.hmacSha256Hex(pairingCode, s.nonce + ":" + s.machineId.orEmpty())
            if (!Crypto.constantTimeEquals(payload.optString("pairingProof").lowercase(), expected)) {
                rejected += s.rejectionKey
                if (lastGoodHost == s.host && explicitHost == null) lastGoodHost = null
                warn("DevConnect: ${s.host} failed the pairing check")
                s.close()
                return
            }
        }
        s.trusted = s.trust != "none" // loopback, or pairing with the proof checked above
        effectiveDeviceId = payload.optString("deviceId").ifEmpty { null }
        // With an older desktop (no heartbeat) the session never times out.
        s.socket.soTimeout = if (s.heartbeatMs > 0) 3 * s.heartbeatMs else 0
        synchronized(lock) {
            s.phase = Phase.ESTABLISHED
            isConnected = true
            lock.notifyAll()
        }
        lastGoodHost = s.host
        try {
            onConnected?.invoke(s.host, s.machineId)
        } catch (_: Exception) {
        }
    }

    /** Sends [text] on [s] ahead of the outbox: handshake and protocol replies, which carry no captured data. */
    private fun queueControl(s: Session, text: String) = queueControl(s, 0x1, text.toByteArray(Charsets.UTF_8))

    private fun queueControl(s: Session, opcode: Int, data: ByteArray) {
        synchronized(lock) {
            if (session !== s) return
            control.addLast(Frame(s, opcode, data))
            lock.notifyAll()
        }
    }

    private fun envelope(type: String, payload: JSONObject, correlationId: String? = null): String =
        JSONObject()
            .put("id", UUID.randomUUID().toString())
            .put("type", type)
            .put("deviceId", deviceId)
            .put("timestamp", System.currentTimeMillis())
            .put("payload", payload)
            .apply { if (correlationId != null) put("correlationId", correlationId) }
            .toString()

    /** The writer thread: control frames whenever a socket is open, the outbox only once a session is up. */
    private fun writeLoop() {
        while (true) {
            var frame: Frame? = null
            var target: Session? = null
            var item: Outbox.Item? = null
            synchronized(lock) {
                while (!closed && frame == null && item == null) {
                    frame = control.removeFirstOrNull()
                    if (frame == null) {
                        target = session?.takeIf { it.phase == Phase.ESTABLISHED }
                        item = target?.let { outbox.first() }
                    }
                    if (frame == null && item == null) lock.wait()
                }
            }
            if (closed) return
            val s = frame?.session ?: target ?: continue
            try {
                val f = frame
                if (f != null) writeFrame(s, f.opcode, f.data) else deliver(s, item!!)
            } catch (_: Exception) {
                s.close() // the reader sees it and ends the session; the message stays queued
            }
        }
    }

    private fun deliver(s: Session, item: Outbox.Item) {
        val data = if (s.trusted) item.data else Masking.mask(item.data)
        if (data.size > CHUNK_BYTES && "chunk" in s.capabilities) sendChunked(s, data) else writeFrame(s, 0x1, data)
        synchronized(lock) {
            outbox.removeFirst(item.seq)
            lock.notifyAll()
        }
    }

    /**
     * [data] as `client:chunk {id, data, last}` pieces, one in flight, each
     * waiting for `server:chunk_ack {id}`. A desktop that stops acking makes
     * the message be given up; a lost connection keeps it for the next one.
     */
    private fun sendChunked(s: Session, data: ByteArray) {
        val id = UUID.randomUUID().toString()
        val pieces = splitUtf8(data, CHUNK_BYTES)
        for ((index, piece) in pieces.withIndex()) {
            val acked = CountDownLatch(1)
            s.chunkId = id
            s.chunkAck = acked
            val chunk = JSONObject()
                .put("id", id)
                .put("data", String(piece, Charsets.UTF_8))
                .put("last", index == pieces.lastIndex)
            writeFrame(s, 0x1, envelope("client:chunk", chunk).toByteArray(Charsets.UTF_8))
            val inTime = acked.await(CHUNK_ACK_TIMEOUT_MS, TimeUnit.MILLISECONDS)
            if (session !== s) throw IOException("Connection lost while sending chunks")
            if (!inTime) break
        }
        s.chunkId = null
        s.chunkAck = null
    }

    /** One masked frame (RFC 6455 §5.3), written in slices so a big message isn't copied whole. */
    private fun writeFrame(s: Session, opcode: Int, data: ByteArray) {
        val header = ByteArrayOutputStream(14)
        header.write(0x80 or opcode)
        when {
            data.size <= 125 -> header.write(0x80 or data.size)
            data.size <= 0xFFFF -> {
                header.write(0x80 or 126)
                header.write(data.size shr 8)
                header.write(data.size and 0xFF)
            }
            else -> {
                header.write(0x80 or 127)
                for (i in 7 downTo 0) header.write(((data.size.toLong() shr (8 * i)) and 0xFF).toInt())
            }
        }
        val mask = ByteArray(4).also(random::nextBytes)
        header.write(mask)
        s.output.write(header.toByteArray())
        val slice = ByteArray(minOf(data.size, 64 * 1024))
        var offset = 0
        while (offset < data.size) {
            val n = minOf(slice.size, data.size - offset)
            for (i in 0 until n) slice[i] = (data[offset + i].toInt() xor mask[(offset + i) % 4].toInt()).toByte()
            s.output.write(slice, 0, n)
            offset += n
        }
        s.output.flush()
    }

    companion object {
        /** What this SDK implements of protocol v2. */
        internal val CAPABILITIES = listOf("heartbeat", "pairing", "correlation", "ack", "breakpoints", "chunk")

        private val LOOPBACK_HOSTS = setOf("localhost", "127.0.0.1", "::1", "10.0.2.2", "10.0.3.2")

        /** `host|machineId` pairs that failed the pairing check, skipped for the rest of the process. */
        private val rejected: MutableSet<String> = Collections.synchronizedSet(mutableSetOf())

        /** `loopback` for this machine (adb reverse, an emulator's host alias), else `pairing` with a code, else `none`. */
        internal fun trustFor(host: String, hasPairingCode: Boolean): String = when {
            host.lowercase().trim('[', ']') in LOOPBACK_HOSTS -> "loopback"
            hasPairingCode -> "pairing"
            else -> "none"
        }

        /** [data] in pieces of at most [maxBytes], never splitting a UTF-8 character. */
        internal fun splitUtf8(data: ByteArray, maxBytes: Int): List<ByteArray> {
            val pieces = mutableListOf<ByteArray>()
            var start = 0
            while (start < data.size) {
                var end = minOf(start + maxBytes, data.size)
                while (end < data.size && end > start + 1 && (data[end].toInt() and 0xC0) == 0x80) end--
                pieces += data.copyOfRange(start, end)
                start = end
            }
            return pieces
        }

        private fun deviceName(): String {
            val manufacturer = android.os.Build.MANUFACTURER.orEmpty().trim()
            val model = android.os.Build.MODEL.orEmpty().trim()
            return when {
                model.isEmpty() -> manufacturer.ifEmpty { "Android device" }
                manufacturer.isEmpty() || model.startsWith(manufacturer, ignoreCase = true) -> model
                else -> "$manufacturer $model"
            }
        }

        private fun warn(message: String) {
            try {
                android.util.Log.w("DevConnect", message)
            } catch (_: RuntimeException) {
                System.err.println(message) // JVM tests: android.util.Log isn't there
            }
        }

        // RFC 6455 §1.3 — magic GUID concatenated with the client's
        // Sec-WebSocket-Key before SHA-1 hashing for the server's
        // Sec-WebSocket-Accept.
        private const val WEB_SOCKET_MAGIC_GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"

        /** A server message past this is cut (its bytes are still read), so a runaway desktop can't OOM the app. */
        private const val MAX_FRAME_BYTES = 8 * 1024 * 1024
        private const val MAX_RECONNECT_DELAY_MS = 30_000L
        private const val CONNECT_TIMEOUT_MS = 5_000
        private const val HANDSHAKE_TIMEOUT_MS = 10_000
        private const val DISCOVERY_INTERVAL_MS = 60_000L
        internal const val CHUNK_BYTES = 256 * 1024
        private const val CHUNK_ACK_TIMEOUT_MS = 15_000L
    }
}
