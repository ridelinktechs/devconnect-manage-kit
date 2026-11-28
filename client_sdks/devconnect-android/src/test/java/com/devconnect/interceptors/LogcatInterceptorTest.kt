package com.devconnect.interceptors

import com.devconnect.TestDevConnect
import logcat.LogPriority
import logcat.LogcatLogger
import logcat.logcat
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * square/logcat asks `isLoggable` before every `log`; the proxy answered
 * null for it, an NPE in every `logcat {}` call of the app.
 */
class LogcatInterceptorTest {

    @After
    fun off() = TestDevConnect.disable()

    @Test
    fun `logcat calls reach DevConnect and the app's own logger`() {
        val seen = mutableListOf<String>()
        LogcatLogger.install(object : LogcatLogger {
            override fun isLoggable(priority: LogPriority) = priority >= LogPriority.INFO

            override fun log(priority: LogPriority, tag: String, message: String) {
                seen += "$priority $tag $message"
            }
        })
        TestDevConnect.enable()

        DevConnectLogcatInterceptor.install()
        logcat(LogPriority.WARN, "Auth") { "token expiring" }
        logcat(LogPriority.DEBUG, "Auth") { "details" }

        assertEquals(listOf("WARN Auth token expiring"), seen)
        val logs = TestDevConnect.payloads("client:log").map { it.getString("level") + " " + it.getString("message") }
        assertTrue(logs.toString(), logs.containsAll(listOf("warn token expiring", "debug details")))

        val installed = LogcatLogger.logger
        assertEquals(installed, installed)
        installed.hashCode()
        assertTrue(installed.toString().startsWith("DevConnectLogcatLogger"))
    }

    /** logcat 0.2+ runs every logger itself: forwarding to them printed each log twice. */
    @Test
    fun `logcat 0_2 and later - DevConnect joins the app's loggers, each log goes once`() {
        val printed = mutableListOf<String>()
        logcat.v2.LogcatLogger.install()
        logcat.v2.LogcatLogger.loggers += object : logcat.v2.LogcatLogger {
            override fun isLoggable(priority: logcat.v2.LogPriority, tag: String) = priority >= logcat.v2.LogPriority.INFO

            override fun log(priority: logcat.v2.LogPriority, tag: String, message: String) {
                printed += "$priority $tag $message"
            }
        }
        TestDevConnect.enable()

        DevConnectLogcatInterceptor.installInto(logcat.v2.LogcatLogger::class.java)
        logcat.v2.logcat("Auth", logcat.v2.LogPriority.WARN) { "token expiring" }
        logcat.v2.logcat("Auth", logcat.v2.LogPriority.DEBUG) { "details" }

        assertEquals(listOf("WARN Auth token expiring"), printed)
        assertEquals(1, logcat.v2.LogcatLogger.installs)
        val logs = TestDevConnect.payloads("client:log").map { it.getString("level") + " " + it.getString("message") }
        assertEquals(listOf("warn token expiring", "debug details"), logs.filter { !it.contains("interceptor installed") })
    }
}
