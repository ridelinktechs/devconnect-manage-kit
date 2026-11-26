package com.devconnect.interceptors

import com.devconnect.TestDevConnect
import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test
import java.net.HttpURLConnection
import java.net.InetAddress
import java.net.ServerSocket
import java.net.URL
import javax.net.ssl.HttpsURLConnection
import kotlin.concurrent.thread

/**
 * The wrapper used to hand the app only the first 1 MB of a response, and
 * wasn't an HttpsURLConnection, so Volley's HurlStack failed to cast it.
 */
class HttpURLConnectionInterceptorTest {

    @After
    fun off() = TestDevConnect.disable()

    @Test
    fun `the app reads the whole body while the report keeps a capped copy`() {
        TestDevConnect.enable()
        val video = ByteArray(3 * 1024 * 1024) { it.toByte() }
        val json = "[" + List(60_000) { "\"0123456789\"" }.joinToString(",") + "]"

        val videoRead = serve("video/mp4", video) { url ->
            DevConnectHttpURLConnection.open(url).inputStream.use { it.readBytes() }
        }
        val jsonRead = serve("application/json", json.toByteArray()) { url ->
            DevConnectHttpURLConnection.open(url).inputStream.use { it.readBytes() }
        }

        assertArrayEquals(video, videoRead)
        assertEquals(json, String(jsonRead))
        val (first, second) = TestDevConnect.payloads("client:network:request_complete")
        assertEquals("<${video.size} bytes>", first.getString("responseBody"))
        assertEquals(json.take(256 * 1024), second.getString("responseBody"))
        assertTrue(second.getBoolean("bodyTruncated"))
        assertEquals(200, second.getInt("statusCode"))
    }

    @Test
    fun `an https connection is wrapped as one, and nothing is wrapped while disabled`() {
        val https = object : HttpsURLConnection(URL("https://example.com")) {
            override fun connect() = Unit
            override fun disconnect() = Unit
            override fun usingProxy() = false
            override fun getCipherSuite() = "TLS_AES_128_GCM_SHA256"
            override fun getLocalCertificates() = null
            override fun getServerCertificates() = emptyArray<java.security.cert.Certificate>()
        }

        assertSame(https, DevConnectHttpURLConnection.wrap(https))

        TestDevConnect.enable()
        val wrapped = DevConnectHttpURLConnection.wrap(https)
        assertTrue(wrapped is HttpsURLConnection)
        assertEquals("TLS_AES_128_GCM_SHA256", (wrapped as HttpsURLConnection).cipherSuite)
    }

    /** Answers one GET with [body] on a loopback port, while [client] reads it from that URL. */
    private fun serve(contentType: String, body: ByteArray, client: (String) -> ByteArray): ByteArray {
        ServerSocket(0, 1, InetAddress.getLoopbackAddress()).use { server ->
            val worker = thread {
                server.accept().use { socket ->
                    val input = socket.getInputStream().bufferedReader()
                    while (input.readLine()?.isNotEmpty() == true) Unit
                    socket.getOutputStream().apply {
                        write("HTTP/1.1 200 OK\r\nContent-Type: $contentType\r\nContent-Length: ${body.size}\r\nConnection: close\r\n\r\n".toByteArray())
                        write(body)
                        flush()
                    }
                }
            }
            val read = client("http://127.0.0.1:${server.localPort}/")
            worker.join(5_000)
            return read
        }
    }
}
