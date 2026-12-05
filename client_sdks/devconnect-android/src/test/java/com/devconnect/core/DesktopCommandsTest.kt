package com.devconnect.core

import com.devconnect.DevConnect
import com.devconnect.TestDevConnect
import org.json.JSONObject
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

/** Every command gets an answer that carries its correlationId (protocol v2 §7). */
class DesktopCommandsTest {

    @Before
    fun on() = TestDevConnect.enable()

    @After
    fun off() {
        TestDevConnect.disable()
        DevConnect.storages.clear()
        DevConnect.commandHandlers.clear()
        DevConnect.networkLatencyMs = 0
        DevConnect.onStateRestore = null
    }

    private fun command(type: String, payload: String = "{}", id: String = "cmd-$type") =
        DesktopCommands.handle(type, JSONObject("""{"id":"$id","type":"$type","correlationId":"$id","payload":$payload}"""))

    private fun answer(type: String): JSONObject {
        val deadline = System.currentTimeMillis() + 5_000
        while (true) {
            TestDevConnect.messages(type).firstOrNull()?.let { return it }
            check(System.currentTimeMillis() < deadline) { "no $type" }
            Thread.sleep(10)
        }
    }

    @Test
    fun `a command without a result of its own is acked, an unknown one rejected`() {
        command("server:network:throttle", """{"latencyMs":5}""", id = "t1")
        command("server:dev_menu", id = "d1")

        val ack = answer("client:command_ack")
        assertEquals("t1", ack.getString("correlationId"))
        assertEquals("server:network:throttle", ack.getJSONObject("payload").getString("command"))
        val rejected = answer("client:command_rejected")
        assertEquals("d1", rejected.getString("correlationId"))
        assertEquals("unsupported", rejected.getJSONObject("payload").getString("reason"))
    }

    @Test
    fun `a custom command's result echoes the correlationId, a missing one is rejected`() {
        DevConnect.registerCommand("ping") { args -> mapOf("pong" to args?.get("n")) }

        command("server:custom:command", """{"command":"ping","args":{"n":3}}""", id = "c1")
        command("server:custom:command", """{"command":"nope"}""", id = "c2")

        val result = answer("client:custom:command_result")
        assertEquals("c1", result.getString("correlationId"))
        assertEquals(3, result.getJSONObject("payload").getJSONObject("result").getInt("pong"))
        val rejected = answer("client:command_rejected")
        assertEquals("c2", rejected.getString("correlationId"))
        assertEquals("no_handler", rejected.getJSONObject("payload").getString("reason"))
    }

    @Test
    fun `a query on a database that isn't registered fails instead of running elsewhere`() {
        command("server:database:query", """{"database":"missing","sql":"DELETE FROM users"}""", id = "q1")

        val result = answer("client:database:query_result")
        assertEquals("q1", result.getString("correlationId"))
        assertTrue(result.getJSONObject("payload").getString("error").contains("missing"))
    }

    @Test
    fun `a restore with no handler is rejected, with one it is acked`() {
        command("server:state:restore", """{"state":{"a":1}}""", id = "r1")
        assertEquals("no_handler", answer("client:command_rejected").getJSONObject("payload").getString("reason"))

        DevConnect.onStateRestore = {}
        command("server:state:restore", """{"state":{"a":1}}""", id = "r2")
        assertEquals("r2", answer("client:command_ack").getString("correlationId"))
    }

    @Test
    fun `secure stores show their keys but never their values`() {
        DevConnect.registerStorage("secure_storage:vault", store(mutableMapOf("token" to "abc")))
        DevConnect.registerStorage("shared_preferences:prefs", store(mutableMapOf("theme" to "dark")))

        command("server:storage:request_all", id = "s1")

        val deadline = System.currentTimeMillis() + 5_000
        while (TestDevConnect.payloads("client:storage:all_data").size < 2) {
            check(System.currentTimeMillis() < deadline)
            Thread.sleep(10)
        }
        val byType = TestDevConnect.payloads("client:storage:all_data").associateBy { it.getString("storageType") }
        assertEquals("***", byType.getValue("secure_storage:vault").getJSONObject("entries").getString("token"))
        assertEquals("dark", byType.getValue("shared_preferences:prefs").getJSONObject("entries").getString("theme"))

        DevConnect.reportStorageOperation("secure_storage:vault", "pin", "1234", "write")
        assertEquals("***", TestDevConnect.payloads("client:storage:operation").single().getString("value"))
    }

    private fun store(values: MutableMap<String, Any?>) = object : DevConnect.StorageAdapter {
        override fun getAll(): Map<String, Any?> = values
        override fun set(key: String, value: Any?) {
            values[key] = value
        }
        override fun remove(key: String) {
            values.remove(key)
        }
        override fun clear() = values.clear()
    }
}
