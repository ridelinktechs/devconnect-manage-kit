package com.devconnect.interceptors

import com.devconnect.TestDevConnect
import io.ktor.client.HttpClient
import io.ktor.client.engine.mock.MockEngine
import io.ktor.client.engine.mock.respond
import io.ktor.client.request.post
import io.ktor.client.request.setBody
import io.ktor.client.statement.bodyAsText
import io.ktor.http.ContentType
import io.ktor.http.HttpHeaders
import io.ktor.http.HttpStatusCode
import io.ktor.http.contentType
import io.ktor.http.headersOf
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** The Ktor "plugin" used to be a manual reporter: `install(DevConnect.ktorPlugin())` didn't compile. */
class DevConnectKtorTest {

    private val client = HttpClient(MockEngine {
        respond("""{"ok":true}""", HttpStatusCode.Created, headersOf(HttpHeaders.ContentType, "application/json"))
    }) {
        install(DevConnectKtor)
    }

    @After
    fun off() = TestDevConnect.disable()

    private fun post() = runBlocking {
        client.post("https://api.example.com/items?page=1") {
            contentType(ContentType.Application.Json)
            setBody("""{"a":1}""")
        }.bodyAsText()
    }

    @Test
    fun `a request and its response are reported, and the app still reads its body`() {
        TestDevConnect.enable()

        assertEquals("""{"ok":true}""", post())

        val start = TestDevConnect.payloads("client:network:request_start").single()
        val complete = TestDevConnect.payloads("client:network:request_complete").single()
        assertEquals(start.getString("requestId"), complete.getString("requestId"))
        assertEquals("POST", complete.getString("method"))
        assertEquals("https://api.example.com/items?page=1", complete.getString("url"))
        assertEquals(201, complete.getInt("statusCode"))
        assertEquals("""{"a":1}""", complete.getString("requestBody"))
        assertEquals("""{"ok":true}""", complete.getString("responseBody"))
        assertTrue(complete.getJSONObject("requestHeaders").getString("Content-Type").startsWith("application/json"))
        assertTrue(complete.getBoolean("bodyReplayable"))
    }

    @Test
    fun `with DevConnect off nothing is reported`() {
        assertEquals("""{"ok":true}""", post())
        assertTrue(TestDevConnect.payloads("client:network:request_complete").isEmpty())
    }
}
