package com.devconnect.interceptors

import com.devconnect.DevConnect
import com.devconnect.TestDevConnect
import com.devconnect.core.Replay
import com.devconnect.core.Reports
import okhttp3.Interceptor
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import okio.Buffer
import org.json.JSONObject
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/** Replay (protocol v2 §8) and breakpoints (§9) on OkHttp calls. */
class ReplayAndBreakpointsTest {

    /** What reached the fake network: method, url, a header and the body. */
    private val sent = CopyOnWriteArrayList<String>()
    private val client = OkHttpClient.Builder()
        .addInterceptor(OkHttpInterceptor())
        .addInterceptor(Interceptor { chain ->
            val request = chain.request()
            val body = request.body?.let { Buffer().also(it::writeTo).readUtf8() }
            sent += "${request.method} ${request.url.encodedPath} ${request.header("X-Token")} $body"
            Response.Builder().request(request).protocol(Protocol.HTTP_1_1).code(200).message("OK")
                .body("""{"ok":true}""".toResponseBody("application/json".toMediaType())).build()
        })
        .build()

    @Before
    fun on() = TestDevConnect.enable()

    @After
    fun off() {
        Breakpoints.reset()
        DevConnect.breakpointTimeoutMs = 60_000
        TestDevConnect.disable()
    }

    private fun post(path: String = "/login") = Request.Builder()
        .url("https://api.example.com$path")
        .header("X-Token", "t1")
        .post("""{"a":1}""".toRequestBody("application/json".toMediaType()))
        .build()

    private fun waitFor(what: String, condition: () -> Boolean) {
        val deadline = System.currentTimeMillis() + 5_000
        while (!condition()) {
            check(System.currentTimeMillis() < deadline) { "timed out waiting for $what" }
            Thread.sleep(10)
        }
    }

    private fun completes() = TestDevConnect.payloads("client:network:request_complete")

    @Test
    fun `a remembered call goes out again through the app's client, as it was or edited`() {
        client.newCall(post()).execute().close()
        val original = completes().single().getString("requestId")

        assertNull(Replay.run(JSONObject().put("requestId", original).put("edited", false)))
        waitFor("the replay") { completes().size == 2 }
        val edits = JSONObject()
            .put("requestId", original)
            .put("edited", true)
            .put("method", "PUT")
            .put("url", "https://api.example.com/edited")
            .put("headers", JSONObject().put("X-Token", "t2").put("Content-Type", "application/json"))
            .put("body", """{"a":2}""")
        assertNull(Replay.run(edits))
        waitFor("the edited replay") { completes().size == 3 }

        assertEquals(
            listOf("POST /login t1 {\"a\":1}", "POST /login t1 {\"a\":1}", "PUT /edited t2 {\"a\":2}"),
            sent.toList(),
        )
        assertEquals(listOf(original, original), completes().drop(1).map { it.getString("replayOf") })
    }

    @Test
    fun `a body the desktop never had can't be sent again`() {
        Reports.reportNetworkStart("cut", "POST", "https://api.example.com/x", null, "{\"a\":", bodyReplayable = false)

        val notCached = JSONObject().put("requestId", "cut").put("edited", false)
            .put("method", "POST").put("url", "https://api.example.com/x").put("body", "{\"a\":")
        val placeholder = JSONObject().put("requestId", "gone").put("edited", true)
            .put("method", "POST").put("url", "https://api.example.com/x").put("body", "<5000 bytes>")

        assertEquals("body_unavailable", Replay.run(notCached))
        assertEquals("body_unavailable", Replay.run(placeholder))
    }

    @Test
    fun `a held request goes out with the desktop's edits`() {
        Breakpoints.update(rules("""{"id":"b1","method":"POST","urlPattern":"/login","stage":"request"}"""))
        val call = Executors.newSingleThreadExecutor().submit<Int> { client.newCall(post()).execute().use { it.code } }

        waitFor("the hit") { TestDevConnect.payloads("client:breakpoint:hit").isNotEmpty() }
        val hit = TestDevConnect.payloads("client:breakpoint:hit").single()
        assertEquals("b1", hit.getString("ruleId"))
        assertEquals("t1", hit.getJSONObject("request").getJSONObject("headers").getString("X-Token"))
        assertTrue("sent before the desktop resumed it", sent.isEmpty())
        val edited = JSONObject().put("headers", JSONObject().put("X-Token", "t9").put("Content-Type", "application/json"))
            .put("body", """{"a":9}""")
        assertTrue(Breakpoints.resume(hit.getString("hitId"), JSONObject().put("action", "continue").put("request", edited)))

        assertEquals(200, call.get(5, TimeUnit.SECONDS))
        assertEquals(listOf("POST /login t9 {\"a\":9}"), sent.toList())
    }

    @Test
    fun `an aborted request fails, an edited response reaches the app`() {
        Breakpoints.update(rules("""{"id":"a","urlPattern":"/abort","stage":"request"},{"id":"r","urlPattern":"/teapot","stage":"response"}"""))
        val pool = Executors.newFixedThreadPool(2)
        val aborted = pool.submit<String> { runCatching { client.newCall(post("/abort")).execute() }.exceptionOrNull()?.message }
        val edited = pool.submit<String> { client.newCall(post("/teapot")).execute().use { "${it.code} ${it.body.string()}" } }

        waitFor("both hits") { TestDevConnect.payloads("client:breakpoint:hit").size == 2 }
        for (hit in TestDevConnect.payloads("client:breakpoint:hit")) {
            val resume = if (hit.getString("ruleId") == "a") {
                JSONObject().put("action", "abort")
            } else {
                assertEquals("""{"ok":true}""", hit.getJSONObject("response").getString("body"))
                JSONObject().put("action", "continue").put("response", JSONObject().put("status", 418).put("body", "teapot"))
            }
            Breakpoints.resume(hit.getString("hitId"), resume)
        }

        assertEquals(Breakpoints.ABORT_MESSAGE, aborted.get(5, TimeUnit.SECONDS))
        assertEquals("418 teapot", edited.get(5, TimeUnit.SECONDS))
    }

    @Test
    fun `a hit nobody resumes goes on unmodified after the timeout`() {
        DevConnect.breakpointTimeoutMs = 200
        Breakpoints.update(rules("""{"id":"t","method":"*","urlPattern":".*","stage":"both"}"""))

        val response = client.newCall(post()).execute().use { it.code }

        assertEquals(200, response)
        assertEquals(listOf("POST /login t1 {\"a\":1}"), sent.toList())
        assertEquals(2, TestDevConnect.payloads("client:breakpoint:timeout").size)
    }

    private fun rules(vararg json: String) = JSONObject("""{"rules":[${json.joinToString(",")}]}""")
}
