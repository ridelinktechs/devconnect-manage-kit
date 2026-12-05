package com.devconnect.client

import com.devconnect.DevConnect
import com.devconnect.TestDevConnect
import com.devconnect.core.Startup
import com.devconnect.interceptors.MockRuleStore
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import org.json.JSONObject
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

class WebSocketClientTest {

    private val desktops = mutableListOf<FakeDesktop>()
    private val clients = mutableListOf<WebSocketClient>()

    @After
    fun closeAll() {
        clients.forEach { it.disconnect() }
        desktops.forEach { it.close() }
    }

    private fun desktop(
        pairingCode: String? = null,
        capabilities: List<String> = emptyList(),
        heartbeatMs: Int? = null,
        receiveBufferSize: Int? = null,
    ) = FakeDesktop(
        pairingCode = pairingCode,
        capabilities = capabilities,
        heartbeatMs = heartbeatMs,
        receiveBufferSize = receiveBufferSize,
    ).also { desktops += it }

    private fun client(port: Int, host: String = "127.0.0.1", pairingCode: String? = null) =
        WebSocketClient(host, port, "device", "app", "1.0", pairingCode = pairingCode).also { clients += it }

    /**
     * [WebSocketClient.send] used to launch every write on the shared
     * Dispatchers.IO. When the desktop stops reading (hung, laptop asleep,
     * half-open link) each write blocks, so each message parked one of the
     * app's IO threads and the rest piled up behind them without bound.
     */
    @Test
    fun `a desktop that stops reading parks only the writer thread`() {
        val desktop = desktop(receiveBufferSize = 16 * 1024) // writes block after a few hundred KB
        val client = client(desktop.port)
        client.connect()
        desktop.accept()
        waitFor { client.isConnected }

        val count = 5000
        val padding = "x".repeat(8 * 1024)
        repeat(count) { client.send("$it $padding") }

        val ioFree = CountDownLatch(1)
        CoroutineScope(Dispatchers.IO).launch { ioFree.countDown() }
        assertTrue("the app's IO threads are parked", ioFree.await(5, TimeUnit.SECONDS))

        // The desktop reads again: in order, newest kept, backlog bounded (5 MB).
        val received = mutableListOf<Int>()
        while (received.lastOrNull() != count - 1) {
            received += desktop.readFrame().substringBefore(' ').toInt()
        }
        assertTrue("out of order", received.zipWithNext().all { (a, b) -> a < b })
        assertTrue("backlog not bounded: ${received.size}", received.size < count)
    }

    @Test
    fun `a message of megabytes goes out as one frame when the desktop can't take chunks`() {
        val desktop = desktop()
        val client = client(desktop.port)
        client.connect()
        desktop.accept()
        val message = "ą".repeat(3 * 1024 * 1024)

        client.send(message)

        assertEquals(message, desktop.readFrame())
    }

    @Test
    fun `a big message goes out in acked chunks, one at a time`() {
        val desktop = desktop(capabilities = listOf("chunk"))
        val client = client(desktop.port)
        client.connect()
        desktop.accept()
        val message = """{"type":"client:log","payload":{"message":"${"ą€x".repeat(200_000)}"}}"""

        client.send(message)
        client.send("after")

        val joined = StringBuilder()
        while (true) {
            val chunk = desktop.next("client:chunk").getJSONObject("payload")
            assertTrue(chunk.getString("data").toByteArray().size <= 256 * 1024)
            joined.append(chunk.getString("data"))
            if (chunk.getBoolean("last")) {
                desktop.push(desktop.message("server:chunk_ack", JSONObject().put("id", chunk.getString("id"))))
                break
            }
            assertTrue("a piece went out before the last one was acked", desktop.quietFor(300))
            desktop.push(desktop.message("server:chunk_ack", JSONObject().put("id", chunk.getString("id"))))
        }
        assertEquals(message, joined.toString())
        assertEquals("after", desktop.readFrame())
    }

    @Test
    fun `the handshake carries the v2 fields and nothing goes out before the ack`() {
        val desktop = desktop()
        val client = client(desktop.port)
        client.send("queued before connecting")
        client.connect()

        val handshake = desktop.accept()!!.getJSONObject("payload")

        assertTrue(Regex("[0-9a-f]{32}").matches(handshake.getString("nonce")))
        assertEquals("loopback", handshake.getString("trust"))
        assertEquals(WebSocketClient.CAPABILITIES, handshake.getJSONArray("capabilities").let { a -> List(a.length()) { a.getString(it) } })
        assertEquals("device", handshake.getJSONObject("deviceInfo").getString("deviceId"))
        assertFalse(handshake.getJSONObject("deviceInfo").getString("deviceName").contains("localhost"))
        assertEquals("queued before connecting", desktop.readFrame())
    }

    @Test
    fun `a desktop that proves the pairing code gets the queue`() {
        val desktop = desktop(pairingCode = "K7QM-2PXA")
        val client = client(desktop.port, pairingCode = "K7QM-2PXA")
        client.send("queued")
        client.connect()

        desktop.accept()

        assertEquals("queued", desktop.readFrame())
        waitFor { client.isConnected }
    }

    @Test
    fun `a desktop without the right proof gets nothing and is skipped after`() {
        for (proof in listOf<(String) -> String?>({ "0".repeat(64) }, { null })) {
            val desktop = desktop(pairingCode = "OTHER-CODE")
            val client = client(desktop.port, pairingCode = "K7QM-2PXA")
            client.send("secret")
            client.connect()

            desktop.accept(proof)

            assertTrue("the client sent something or stayed", desktop.closesWithoutSending())
            assertFalse(client.isConnected)
            // It comes back after its backoff, hears the same machineId and leaves before any handshake.
            assertNull(desktop.accept())
            client.disconnect()
        }
    }

    @Test
    fun `pings are answered and a silent desktop is dropped after three heartbeats`() {
        val desktop = desktop(heartbeatMs = 200)
        val client = client(desktop.port)
        client.connect()
        desktop.accept()

        desktop.push(desktop.message("server:ping", JSONObject().put("t", 42)))
        assertEquals(42, desktop.next("client:pong").getJSONObject("payload").getInt("t"))

        val started = System.currentTimeMillis()
        assertTrue(desktop.closesWithoutSending())
        assertTrue(System.currentTimeMillis() - started < 3_000)
        waitFor { !client.isConnected }
    }

    @Test
    fun `an untrusted session gets commands refused and credentials masked`() {
        val desktop = desktop()
        val client = client(desktop.port, host = "0.0.0.0") // not loopback, no pairing code: trust "none"
        val commands = mutableListOf<String>()
        client.onServerMessage = { type, _ -> commands += type }
        client.connect()
        assertEquals("none", desktop.accept()!!.getJSONObject("payload").getString("trust"))

        desktop.push(desktop.message("server:storage:clear", JSONObject(), id = "cmd-1"))
        val rejected = desktop.next("client:command_rejected")
        assertEquals("cmd-1", rejected.getString("correlationId"))
        assertEquals("server:storage:clear", rejected.getJSONObject("payload").getString("command"))
        assertEquals("not_paired", rejected.getJSONObject("payload").getString("reason"))
        assertTrue(commands.isEmpty())

        client.send(networkEvent())
        val sent = desktop.next("client:network:request_complete").getJSONObject("payload")
        assertEquals("[REDACTED]", sent.getJSONObject("requestHeaders").getString("Authorization"))
        assertEquals("application/json", sent.getJSONObject("requestHeaders").getString("Accept"))
        assertEquals("[REDACTED]", sent.getJSONObject("responseHeaders").getString("Set-Cookie"))
        assertEquals("https://api.example.com/login?access_token=[REDACTED]&page=2", sent.getString("url"))
        val body = JSONObject(sent.getString("requestBody"))
        assertEquals("[REDACTED]", body.getString("password"))
        assertEquals("ada", body.getString("user"))
        assertEquals("grant_type=password&client_secret=[REDACTED]", sent.getString("responseBody"))
    }

    @Test
    fun `a trusted session gets commands and the captured values as they are`() {
        val desktop = desktop()
        val client = client(desktop.port)
        val commands = mutableListOf<String>()
        client.onServerMessage = { type, _ -> commands += type }
        client.connect()
        desktop.accept()

        desktop.push(desktop.message("server:storage:clear", JSONObject()))
        client.send(networkEvent())

        val sent = desktop.next("client:network:request_complete").getJSONObject("payload")
        assertEquals("Bearer abc", sent.getJSONObject("requestHeaders").getString("Authorization"))
        waitFor { commands == listOf("server:storage:clear") }
    }

    @Test
    fun `throttle and mock rules end when the desktop goes away`() {
        val desktop = desktop()
        TestDevConnect.enable()
        try {
            Startup.start(
                Any(), "app", "1.0", null, "127.0.0.1", desktop.port, null,
                false, false, false, false, false, false, false,
            )
            desktop.accept()
            desktop.push(desktop.message("server:network:throttle", JSONObject().put("offline", true)))
            desktop.push(JSONObject("""{"type":"server:mock_rules_update","payload":{"rules":[{"id":"r","match":{"url":".*"}}]}}"""))
            waitFor { offline() && mocked() }

            desktop.dropConnection()

            waitFor { !offline() && !mocked() }
        } finally {
            DevConnect.disconnect()
            TestDevConnect.disable()
        }
    }

    private fun networkEvent() = JSONObject()
        .put("type", "client:network:request_complete")
        .put("payload", JSONObject()
            .put("url", "https://api.example.com/login?access_token=abc&page=2")
            .put("requestHeaders", JSONObject().put("Authorization", "Bearer abc").put("Accept", "application/json"))
            .put("responseHeaders", JSONObject().put("Set-Cookie", "sid=1"))
            .put("requestBody", """{"user":"ada","password":"hunter2"}""")
            .put("responseBody", "grant_type=password&client_secret=s3cr3t"))
        .toString()

    private fun offline() = runCatching { DevConnect.applyNetworkConditions() }.isFailure

    private fun mocked() = MockRuleStore.findMatch("GET", "https://example.com", null) != null

    private fun waitFor(condition: () -> Boolean) {
        val deadline = System.currentTimeMillis() + 5_000
        while (!condition()) {
            check(System.currentTimeMillis() < deadline) { "timed out" }
            Thread.sleep(10)
        }
    }
}
