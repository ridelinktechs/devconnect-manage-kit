package com.devconnect.plugins

import android.app.Activity
import android.app.Application
import android.os.Bundle
import android.os.Looper
import com.devconnect.DevConnect
import com.devconnect.core.CrashStore
import java.lang.Thread.UncaughtExceptionHandler

/**
 * DevConnect Error Monitor Plugin
 *
 * Captures and reports errors from:
 * - Java exceptions (caught exceptions)
 * - Native crashes (uncaught exceptions)
 * - ANR (Application Not Responding)
 */
object ErrorMonitor {
    private var running = false
    private var previousHandler: UncaughtExceptionHandler? = null
    private var appContext: android.content.Context? = null
    // Keep references so we can unregister the callbacks in stop().
    // Without this, the callbacks would leak the Application context for
    // the lifetime of the process — every start() also stacks a fresh
    // set of no-op callbacks on the same Application.
    private var lifecycleCallbacks: android.app.Application.ActivityLifecycleCallbacks? = null
    private var lifecycleApp: android.app.Application? = null

    data class ErrorMonitorOptions(
        val captureCaughtExceptions: Boolean = true,
        val captureANR: Boolean = true,
        val captureNativeCrashes: Boolean = true,
        val captureThreadExceptions: Boolean = true
    )

    /**
     * Start error monitoring
     *
     * Call from Application.onCreate():
     * ```
     * ErrorMonitor.start(this)
     * ```
     */
    fun start(context: android.content.Context, opts: ErrorMonitorOptions = ErrorMonitorOptions()) {
        if (running || !DevConnect.isActive) return
        running = true
        appContext = context.applicationContext

        // ---- Uncaught Exception Handler (Native Crashes) ----
        // Two distinct subsystems:
        //   1. Java/Kotlin uncaught exceptions → Thread.setDefaultUncaughtExceptionHandler
        //   2. Native (NDK/JNI) crashes → NativeCrashHandler (sigaction in libdc-native.so)
        // Both run side-by-side because they catch disjoint error classes.
        if (opts.captureNativeCrashes) {
            setupUncaughtExceptionHandler()
            setupNativeCrashHandler()
        }

        // ---- ANR Detection ----
        if (opts.captureANR) {
            setupANRDetection()
        }

        // ---- Activity Lifecycle for exception tracking ----
        if (context is Application) {
            val app = context
            val callbacks = object : Application.ActivityLifecycleCallbacks {
                override fun onActivityCreated(activity: Activity, savedInstanceState: Bundle?) {}
                override fun onActivityStarted(activity: Activity) {}
                override fun onActivityResumed(activity: Activity) {}
                override fun onActivityPaused(activity: Activity) {}
                override fun onActivityStopped(activity: Activity) {}
                override fun onActivitySaveInstanceState(activity: Activity, outState: Bundle) {}
                override fun onActivityDestroyed(activity: Activity) {}
            }
            app.registerActivityLifecycleCallbacks(callbacks)
            lifecycleCallbacks = callbacks
            lifecycleApp = app
        }
    }

    private fun setupUncaughtExceptionHandler() {
        previousHandler = Thread.getDefaultUncaughtExceptionHandler()

        Thread.setDefaultUncaughtExceptionHandler { thread, throwable ->
            try {
                // On disk first: the process dies right after this handler.
                val record = CrashStore.writeException(thread, throwable)
                val client = DevConnect.client
                if (record != null && client != null && client.isConnected) {
                    val payload = org.json.JSONObject(record.readText())
                    DevConnect.send("client:crash", payload)
                    // Sent in time: done. Else the next connection sends the record.
                    if (client.awaitSent(LIVE_CRASH_SEND_MS)) record.delete()
                }
            } catch (_: Throwable) {
                // Reporting must never stop the app's own handler.
            } finally {
                // Call previous handler (Crashlytics, Sentry, the system one that ends the process)
                previousHandler?.uncaughtException(thread, throwable)
            }
        }
    }

    /**
     * Wire [NativeCrashHandler]. The native side installs its own
     * signal handlers in `JNI_OnLoad` (always on — safety net), but
     * `NativeCrashHandler.start()` only *reports* them when enabled.
     * The two halves can be disabled independently via [stop] / a
     * future `autoNativeCrashHandler` flag on `DevConnect.init`.
     */
    private fun setupNativeCrashHandler() {
        NativeCrashHandler.start()
    }

    private fun setupANRDetection() {
        // The previous implementation posted a self-rescheduling Runnable on
        // the main looper and checked `isAnr` as a flag. That fails on a
        // truly stuck main thread — the Runnable never runs, the check
        // never fires. The standalone AnrWatchdog uses a daemon thread that
        // pings the looper instead.
        AnrWatchdog.start()
    }

    /**
     * Report a caught/handled exception
     *
     * Usage:
     * ```
     * try {
     *     // risky code
     * } catch (e: Exception) {
     *     ErrorMonitor.reportCaughtException(e)
     *     throw e // re-throw if needed
     * }
     * ```
     */
    fun reportCaughtException(
        throwable: Throwable,
        context: android.content.Context? = null,
        extra: Map<String, String> = emptyMap()
    ) {
        if (!running) return

        val message = throwable.message ?: "Caught exception"
        val stackTrace = throwable.stackTraceToString()

        sendError(
            platform = "android",
            severity = "error",
            message = message,
            stackTrace = stackTrace,
            source = "caught_exception",
            metadata = extra + mapOf(
                "deviceInfo" to getDeviceInfo(),
                "exceptionClass" to throwable.javaClass.simpleName
            )
        )
    }

    /**
     * Report a native crash from NDK/C++
     */
    fun reportNativeCrash(
        signal: Int,
        stackTrace: String,
        context: android.content.Context? = null
    ) {
        if (!running) return

        sendError(
            platform = "android",
            severity = "crash",
            message = "Native crash (signal: $signal)",
            stackTrace = stackTrace,
            source = "native.crash",
            metadata = mapOf(
                "signal" to signal,
                "deviceInfo" to getDeviceInfo(),
                "isNativeCrash" to true,
            )
        )
    }

    private fun sendError(
        platform: String,
        severity: String,
        message: String,
        stackTrace: String? = null,
        source: String,
        metadata: Map<String, Any> = emptyMap()
    ) {
        // Skip internal DevConnect errors
        if (message.contains("DevConnect") || message.contains("[DC_")) return

        try {
            val payload = mutableMapOf<String, Any?>(
                "platform" to platform,
                "severity" to severity,
                "message" to message,
                "source" to source,
                "deviceInfo" to getDeviceInfo()
            )

            if (stackTrace != null) {
                payload["stackTrace"] = stackTrace
            }

            if (metadata.isNotEmpty()) payload["metadata"] = metadata

            DevConnect.safeSend("client:error", payload)
        } catch (_: Exception) {
            // Never throw in error handler
        }
    }

    private fun getDeviceInfo(): String {
        return try {
            val os = "Android ${android.os.Build.VERSION.SDK_INT}"
            val model = android.os.Build.MODEL
            val manufacturer = android.os.Build.MANUFACTURER
            "$os | $manufacturer $model"
        } catch (_: Exception) {
            "Android unknown"
        }
    }

    private const val LIVE_CRASH_SEND_MS = 1_500L

    fun stop() {
        running = false
        previousHandler?.let {
            Thread.setDefaultUncaughtExceptionHandler(it)
        }
        previousHandler = null
        // Stop the native crash poller so its Dispatchers.IO scope
        // doesn't pin the Application context across test runs.
        NativeCrashHandler.stop()
        // Unregister lifecycle callbacks so the Application context can
        // be GC'd if no other plugin holds it.
        lifecycleCallbacks?.let { lifecycleApp?.unregisterActivityLifecycleCallbacks(it) }
        lifecycleCallbacks = null
        lifecycleApp = null
    }
}