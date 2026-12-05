package com.devconnect.interceptors

import com.devconnect.DevConnect
import com.devconnect.core.CapturedBody
import com.devconnect.core.Reports
import io.ktor.client.plugins.api.ClientPlugin
import io.ktor.client.plugins.api.Send
import io.ktor.client.plugins.api.createClientPlugin
import io.ktor.client.plugins.isSaved
import io.ktor.client.statement.readRawBytes
import io.ktor.http.HttpHeaders
import io.ktor.http.content.OutgoingContent
import java.util.UUID

/**
 * Ktor client plugin (Ktor 3.x): reports every request and its response
 * to DevConnect, like the OkHttp interceptor.
 *
 * ```kotlin
 * val client = HttpClient(OkHttp) { // or CIO, Android, …
 *     install(DevConnectKtor)       // or install(DevConnect.ktorPlugin())
 * }
 * ```
 *
 * Request bodies built in memory (text, JSON, forms) are captured; response
 * bodies are read only once Ktor has saved them (every non-streaming
 * response), so a streamed body (`prepareGet(…).execute { }`) reaches the
 * app untouched and shows as `<stream>`. Does nothing while DevConnect is
 * disabled.
 */
val DevConnectKtor: ClientPlugin<Unit> = createClientPlugin("DevConnect") {
    on(Send) { request ->
        if (!DevConnect.isActive) return@on proceed(request)
        val requestId = UUID.randomUUID().toString()
        val startTime = System.currentTimeMillis()
        val method = request.method.value
        val url = request.url.buildString()
        val content = request.body as? OutgoingContent
        val headers = request.headers.entries().associate { (name, values) -> name to values.joinToString(", ") }
            .let { all -> content?.contentType?.let { all + (HttpHeaders.ContentType to it.toString()) } ?: all }
        val requestBody = when (content) {
            null, is OutgoingContent.NoContent -> CapturedBody.NONE
            is OutgoingContent.ByteArrayContent -> content.bytes().let { CapturedBody.of(it, it.size.toLong(), content.contentType?.toString()) }
            else -> CapturedBody.placeholder(content.contentLength ?: -1)
        }
        Reports.reportNetworkStart(
            requestId, method, url, headers, requestBody.value,
            bodyReplayable = requestBody.replayable, bodyTruncated = requestBody.truncated,
        )
        try {
            if (DevConnect.networkOffline) throw java.net.UnknownHostException("Network is unreachable (simulated by DevConnect)")
            if (DevConnect.networkLatencyMs > 0) kotlinx.coroutines.delay(DevConnect.networkLatencyMs)
            val call = proceed(request)
            val response = call.response
            val responseBody = if (response.isSaved) {
                val bytes = response.readRawBytes()
                CapturedBody.of(bytes, bytes.size.toLong(), response.headers[HttpHeaders.ContentType])
            } else {
                CapturedBody.placeholder(-1)
            }
            Reports.reportNetworkComplete(
                requestId, method, url, response.status.value, startTime, headers,
                response.headers.entries().associate { (name, values) -> name to values.joinToString(", ") },
                requestBody.value, responseBody.value, null,
                bodyReplayable = requestBody.replayable,
                bodyTruncated = requestBody.truncated || responseBody.truncated,
            )
            call
        } catch (e: Throwable) {
            Reports.reportNetworkComplete(
                requestId, method, url, 0, startTime, headers, null, requestBody.value, null,
                e.message ?: e.toString(),
                bodyReplayable = requestBody.replayable, bodyTruncated = requestBody.truncated,
            )
            throw e
        }
    }
}
