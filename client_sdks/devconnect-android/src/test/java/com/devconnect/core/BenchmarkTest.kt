package com.devconnect.core

import com.devconnect.DevConnect
import com.devconnect.TestDevConnect
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Test

/** `client:benchmark` carries its steps (protocol v2 §11); it used to collect them and send none. */
class BenchmarkTest {

    @After
    fun off() = TestDevConnect.disable()

    @Test
    fun `a benchmark is sent with its titled steps and their deltas`() {
        TestDevConnect.enable()

        Reports.benchmarkStart("App Startup", startTime = 1_000)
        Reports.benchmarkStep("App Startup", "Application created", at = 1_500)
        Reports.benchmarkStep("App Startup", at = 1_800)
        DevConnect.benchmarkStop("App Startup")

        val benchmark = TestDevConnect.payloads("client:benchmark").single()
        assertEquals(1_000, benchmark.getLong("startTime"))
        val steps = benchmark.getJSONArray("steps")
        assertEquals(2, steps.length())
        assertEquals("Application created", steps.getJSONObject(0).getString("title"))
        assertEquals(500, steps.getJSONObject(0).getLong("delta"))
        assertEquals("step 2", steps.getJSONObject(1).getString("title"))
        assertEquals(1_800, steps.getJSONObject(1).getLong("timestamp"))
        assertEquals(300, steps.getJSONObject(1).getLong("delta"))
    }
}
