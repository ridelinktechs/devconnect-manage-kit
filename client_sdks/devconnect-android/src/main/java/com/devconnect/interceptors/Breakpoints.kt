package com.devconnect.interceptors

import com.devconnect.DevConnect
import org.json.JSONObject
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/**
 * Breakpoint rules from `server:breakpoints:update` (trusted sessions only,
 * protocol v2 §9) and the requests held at them until the desktop resumes
 * them, the timeout passes or the session ends.
 */
internal object Breakpoints {
    const val ABORT_MESSAGE = "Aborted by DevConnect breakpoint"

    class Rule(val id: String, private val method: String, private val url: Regex?, private val stage: String) {
        fun matches(method: String, url: String, stage: String): Boolean =
            (this.stage == "both" || this.stage == stage) &&
                (this.method == "*" || this.method == method.uppercase()) &&
                this.url?.containsMatchIn(url) == true
    }

    private class Hold {
        val resumed = CountDownLatch(1)
        @Volatile var payload: JSONObject? = null
    }

    @Volatile private var rules: List<Rule> = emptyList()
    private val held = ConcurrentHashMap<String, Hold>()

    /** `{rules: [{id, enabled, method, urlPattern, stage}]}` replaces the whole list. */
    fun update(payload: JSONObject) {
        val list = payload.optJSONArray("rules") ?: org.json.JSONArray()
        rules = (0 until list.length()).mapNotNull { i ->
            val rule = list.optJSONObject(i) ?: return@mapNotNull null
            if (!rule.optBoolean("enabled", true)) return@mapNotNull null
            Rule(
                id = rule.optString("id"),
                method = rule.optString("method", "*").ifEmpty { "*" }.uppercase(),
                url = runCatching { Regex(rule.optString("urlPattern", ".*")) }.getOrNull(),
                stage = rule.optString("stage", "both"),
            )
        }
    }

    fun rule(method: String, url: String, stage: String): Rule? =
        rules.takeIf { it.isNotEmpty() && !onMainThread() }?.firstOrNull { it.matches(method, url, stage) }

    /**
     * Sends the hit and blocks this (never the main) thread until the
     * desktop resumes it: its `server:breakpoint:resume` payload, or null to
     * go on unmodified after a timeout (`client:breakpoint:timeout`) or a
     * lost session.
     */
    fun pause(rule: Rule, stage: String, requestId: String, request: JSONObject, response: JSONObject?): JSONObject? {
        val hitId = UUID.randomUUID().toString()
        val hold = Hold()
        held[hitId] = hold
        DevConnect.send("client:breakpoint:hit", JSONObject()
            .put("hitId", hitId)
            .put("ruleId", rule.id)
            .put("stage", stage)
            .put("requestId", requestId)
            .put("request", request)
            .apply { if (response != null) put("response", response) })
        val inTime = hold.resumed.await(DevConnect.breakpointTimeoutMs, TimeUnit.MILLISECONDS)
        held.remove(hitId)
        if (!inTime) DevConnect.send("client:breakpoint:timeout", JSONObject().put("hitId", hitId))
        return hold.payload
    }

    /** False when [hitId] isn't held (any more). */
    fun resume(hitId: String, payload: JSONObject): Boolean {
        val hold = held.remove(hitId) ?: return false
        hold.payload = payload
        hold.resumed.countDown()
        return true
    }

    /** The session is over: rules go, held requests continue unmodified. */
    fun reset() {
        rules = emptyList()
        val waiting = held.values.toList()
        held.clear()
        waiting.forEach { it.resumed.countDown() }
    }

    private fun onMainThread(): Boolean = try {
        android.os.Looper.getMainLooper()?.thread === Thread.currentThread()
    } catch (_: RuntimeException) {
        false // JVM tests: no Android main thread
    }
}
