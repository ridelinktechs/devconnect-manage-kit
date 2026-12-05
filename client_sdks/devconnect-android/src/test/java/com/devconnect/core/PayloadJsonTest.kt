package com.devconnect.core

import com.devconnect.DevConnect
import com.devconnect.TestDevConnect
import org.json.JSONArray
import org.json.JSONObject
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Android's org.json `wrap()` gives null for any object outside java.*, so a
 * `StateFlow<UiState>` showed `{"uiState":null}`; the org.json jar these
 * tests run on turns such objects into JSON by their getters instead, which
 * hid it. The converter handles app objects itself and never leaves them to
 * `wrap`: a test that relied on `wrap` here would get the JVM's answer.
 */
class PayloadJsonTest {

    data class User(val name: String, val roles: List<String>)
    data class UiState(val loading: Boolean, val user: User?, val tags: Set<String>, val counts: IntArray)

    @After
    fun off() = TestDevConnect.disable()

    @Test
    fun `a data class becomes an object of its properties, at any depth`() {
        val state = jsonValue(UiState(false, User("Ada", listOf("admin")), setOf("a"), intArrayOf(1, 2))) as JSONObject

        assertEquals(false, state.getBoolean("loading"))
        assertEquals("Ada", state.getJSONObject("user").getString("name"))
        assertEquals("admin", state.getJSONObject("user").getJSONArray("roles").getString(0))
        assertEquals("a", state.getJSONArray("tags").getString(0))
        assertEquals(2, state.getJSONArray("counts").getInt(1))
    }

    @Test
    fun `any other object is sent as its toString, never left to wrap`() {
        // The JVM's wrap() would make {"token":"t"} of this from its getter; Android's gives null.
        class Session {
            @Suppress("unused") val token = "t"
            override fun toString() = "Session(signed in)"
        }

        assertEquals("Session(signed in)", jsonValue(Session()))
        assertEquals("Session(signed in)", (jsonValue(mapOf("s" to Session())) as JSONObject).getString("s"))
    }

    @Test
    fun `a state change keeps the value of a StateFlow of a data class`() {
        TestDevConnect.enable()

        DevConnect.reportStateChange("HomeViewModel", "set", null, mapOf("uiState" to User("Ada", emptyList()), "error" to null))

        val next = TestDevConnect.payloads("client:state:change").single().getJSONObject("nextState")
        assertEquals("Ada", next.getJSONObject("uiState").getString("name"))
        assertTrue(next.isNull("error"))
    }

    @Test
    fun `values JSON can't hold are written as text`() {
        val list = jsonValue(listOf(1.0, Double.NaN, 'c', Thread.State.NEW)) as JSONArray

        assertEquals("[1,\"NaN\",\"c\",\"NEW\"]", list.toString().replace("1.0", "1"))
    }
}
