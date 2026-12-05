package com.devconnect

import org.json.JSONObject

/**
 * Turns DevConnect on without initialising it, so every event waits in its
 * pre-init queue where a test reads it; or off again.
 */
object TestDevConnect {
    private val enabled = DevConnect::class.java.getDeclaredField("enabled").apply { isAccessible = true }

    fun enable() {
        enabled.setBoolean(DevConnect, true)
        DevConnect.preInitQueue.clear()
    }

    fun disable() {
        enabled.setBoolean(DevConnect, false)
        DevConnect.preInitQueue.clear()
    }

    /** The payloads of the queued events of [type], oldest first. */
    fun payloads(type: String): List<JSONObject> =
        synchronized(DevConnect.preInitQueue) { DevConnect.preInitQueue.toList() }
            .filter { it.first == type }
            .map { it.second.getJSONObject("payload") }

    /** The whole queued messages (envelopes) of [type], oldest first. */
    fun messages(type: String): List<JSONObject> =
        synchronized(DevConnect.preInitQueue) { DevConnect.preInitQueue.toList() }
            .filter { it.first == type }
            .map { it.second }
}
