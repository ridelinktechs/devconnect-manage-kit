package com.devconnect.core

import com.devconnect.DevConnect
import org.json.JSONObject

/** Builds and sends the profiling, network, benchmark, snapshot, display and async-operation reports. */
internal object Reports {
    fun reportPerformanceMetric(
        metricType: String,
        value: Double,
        label: String?,
        metadata: Map<String, Any>?
    ) {
        DevConnect.send("client:performance:metric", buildPayload {
            put("metricType", metricType)
            put("value", value)
            label?.let { put("label", it) }
            metadata?.let { put("metadata", jsonValue(it)) }
        })
    }

    fun reportMemoryLeak(
        leakType: String,
        severity: String,
        objectName: String,
        detail: String?,
        retainedSizeBytes: Long?,
        stackTrace: String?,
        metadata: Map<String, Any>?
    ) {
        DevConnect.send("client:memory:leak", buildPayload {
            put("leakType", leakType)
            put("severity", severity)
            put("objectName", objectName)
            detail?.let { put("detail", it) }
            retainedSizeBytes?.let { put("retainedSizeBytes", it) }
            stackTrace?.let { put("stackTrace", it) }
            metadata?.let { put("metadata", jsonValue(it)) }
        })
    }

    fun reportNetworkStart(
        requestId: String,
        method: String,
        url: String,
        headers: Map<String, Any?>?,
        body: Any?,
        bodyReplayable: Boolean? = null,
        bodyTruncated: Boolean = false,
        replayOf: String? = null,
    ) {
        if (bodyReplayable == false) Replay.markUnreplayable(requestId)
        try {
            DevConnect.send("client:network:request_start", buildPayload {
                put("requestId", requestId)
                put("method", method)
                put("url", url)
                put("startTime", System.currentTimeMillis())
                headers?.let { put("requestHeaders", headersToJson(it)) }
                body?.let { put("requestBody", jsonValue(it)) }
                putBodyFlags(bodyReplayable, bodyTruncated, replayOf)
            })
        } catch (_: Exception) {}
    }

    /** The §6/§8 fields: `bodyReplayable` when known, `bodyTruncated` only when true, `replayOf` when set. */
    private fun JSONObject.putBodyFlags(bodyReplayable: Boolean?, bodyTruncated: Boolean, replayOf: String?) {
        bodyReplayable?.let { put("bodyReplayable", it) }
        if (bodyTruncated) put("bodyTruncated", true)
        replayOf?.let { put("replayOf", it) }
    }

    fun reportNetworkComplete(
        requestId: String,
        method: String,
        url: String,
        statusCode: Int,
        startTime: Long,
        requestHeaders: Map<String, Any?>?,
        responseHeaders: Map<String, Any?>?,
        requestBody: Any?,
        responseBody: Any?,
        error: String?,
        bodyReplayable: Boolean? = null,
        bodyTruncated: Boolean = false,
        replayOf: String? = null,
    ) {
        val now = System.currentTimeMillis()
        try {
            DevConnect.send("client:network:request_complete", buildPayload {
                put("requestId", requestId)
                put("method", method)
                put("url", url)
                put("statusCode", statusCode)
                put("startTime", startTime)
                put("endTime", now)
                put("duration", now - startTime)
                requestHeaders?.let { put("requestHeaders", headersToJson(it)) }
                responseHeaders?.let { put("responseHeaders", headersToJson(it)) }
                requestBody?.let { put("requestBody", jsonValue(it)) }
                responseBody?.let { put("responseBody", jsonValue(it)) }
                error?.let { put("error", it) }
                putBodyFlags(bodyReplayable, bodyTruncated, replayOf)
            })
        } catch (_: Exception) {}
    }

    /** A running benchmark: its start and its steps (title, epoch ms). */
    private class Benchmark(val startTime: Long) {
        val steps = mutableListOf<Pair<String, Long>>()
    }

    private val benchmarks = java.util.concurrent.ConcurrentHashMap<String, Benchmark>()

    fun benchmarkStart(title: String, startTime: Long = System.currentTimeMillis()) {
        benchmarks[title] = Benchmark(startTime)
    }

    /** Adds a step to [title]; unnamed steps are "step N", like the Flutter SDK's. */
    fun benchmarkStep(title: String, stepTitle: String? = null, at: Long = System.currentTimeMillis()) {
        val benchmark = benchmarks[title] ?: return
        synchronized(benchmark) { benchmark.steps += (stepTitle ?: "step ${benchmark.steps.size + 1}") to at }
    }

    /** Sends `client:benchmark` with its `steps: [{title, timestamp, delta}]` (protocol v2 §11). */
    fun benchmarkStop(title: String) {
        val benchmark = benchmarks.remove(title) ?: return
        val endTime = System.currentTimeMillis()
        val steps = org.json.JSONArray()
        synchronized(benchmark) {
            var previous = benchmark.startTime
            for ((stepTitle, at) in benchmark.steps) {
                steps.put(JSONObject().put("title", stepTitle).put("timestamp", at).put("delta", at - previous))
                previous = at
            }
        }

        DevConnect.send("client:benchmark", buildPayload {
            put("title", title)
            put("startTime", benchmark.startTime)
            put("endTime", endTime)
            put("duration", endTime - benchmark.startTime)
            put("steps", steps)
        })
    }

    fun sendStateSnapshot(stateManager: String, state: Map<String, Any>) {
        DevConnect.send("client:state:snapshot", buildPayload {
            put("stateManager", stateManager)
            put("state", jsonValue(state))
        })
    }

    fun display(
        name: String,
        value: Any?,
        preview: String?,
        image: String?,
        metadata: Map<String, Any>?
    ) {
        DevConnect.send("client:display", buildPayload {
            put("name", name)
            value?.let { put("value", jsonValue(it)) }
            preview?.let { put("preview", it) }
            image?.let { put("image", it) }
            metadata?.let { put("metadata", jsonValue(it)) }
        })
    }

    fun reportAsyncOperation(
        operationType: String,
        description: String,
        status: String,
        duration: Long?,
        sagaName: String?,
        error: String?,
        result: Any?,
        metadata: Map<String, Any>?
    ) {
        DevConnect.send("client:async:operation", buildPayload {
            put("operationType", operationType)
            put("description", description)
            put("status", status)
            duration?.let { put("duration", it) }
            sagaName?.let { put("sagaName", it) }
            error?.let { put("error", it) }
            result?.let { put("result", jsonValue(it)) }
            metadata?.let { put("metadata", jsonValue(it)) }
        })
    }
}
