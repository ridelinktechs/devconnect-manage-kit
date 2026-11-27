package com.devconnect.plugins

import android.app.Activity
import android.app.Application
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import com.devconnect.DevConnect
import com.devconnect.core.AppLifecycle
import com.devconnect.core.Reports
import org.json.JSONObject
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger

private var startupDone = false
private var appStateDone = false
// Hold references to registered ActivityLifecycleCallbacks so we can
// unregister them in stopAppBenchmark() and stop leaking the Application
// context for the lifetime of the process.
private val registeredCallbacks =
    java.util.concurrent.ConcurrentHashMap<Application, MutableList<Application.ActivityLifecycleCallbacks>>()

data class AppBenchmarkOptions(
    val trackStartup: Boolean = true,
    val trackAppState: Boolean = true
)

fun setupAppBenchmark(context: Any? = null, opts: AppBenchmarkOptions = AppBenchmarkOptions()) {
    if (!DevConnect.isActive) return

    // ---- App Startup Benchmark ----
    // From process start (API 24+) to the first frame of the first activity.
    if (opts.trackStartup && !startupDone) {
        startupDone = true
        val title = "App Startup"
        Reports.benchmarkStart(title, AppLifecycle.processStartMillis() ?: System.currentTimeMillis())
        Reports.benchmarkStep(title, "Application created")
        AppLifecycle.afterFirstFrame {
            Reports.benchmarkStep(title, "First activity resumed", AppLifecycle.firstResumedAt)
            Reports.benchmarkStep(title, "First frame drawn", AppLifecycle.firstFrameAt)
            DevConnect.benchmarkStop(title)
        }
    }

    // ---- App State Benchmark (background/foreground) ----
    if (opts.trackAppState && !appStateDone && context is Application) {
        appStateDone = true
        var backgroundTime = 0L

        val app = context
        val callbacks = object : Application.ActivityLifecycleCallbacks {
            private val activeCount = AtomicInteger(0)

            override fun onActivityStarted(activity: Activity) {
                if (activeCount.incrementAndGet() == 1 && backgroundTime > 0) {
                    // Returned to foreground
                    DevConnect.benchmarkStep("App Background")
                    DevConnect.benchmarkStop("App Background")
                    backgroundTime = 0
                }
            }

            override fun onActivityStopped(activity: Activity) {
                if (activeCount.decrementAndGet() == 0) {
                    // Went to background
                    backgroundTime = System.currentTimeMillis()
                    DevConnect.benchmarkStart("App Background")
                    DevConnect.benchmarkStep("App Background")
                }
            }

            override fun onActivityCreated(activity: Activity, savedInstanceState: Bundle?) {}
            override fun onActivityResumed(activity: Activity) {}
            override fun onActivityPaused(activity: Activity) {}
            override fun onActivitySaveInstanceState(activity: Activity, outState: Bundle) {}
            override fun onActivityDestroyed(activity: Activity) {}
        }
        registerCallback(app, callbacks)
    }
}

fun stopAppBenchmark() {
    startupDone = false
    appStateDone = false
    // Unregister every callback we've previously registered so the
    // Application can be GC'd if no other plugin holds it.
    for ((app, callbacks) in registeredCallbacks) {
        for (cb in callbacks) {
            try {
                app.unregisterActivityLifecycleCallbacks(cb)
            } catch (_: Exception) {
                // Application may already be gone (process death) —
                // nothing to do.
            }
        }
    }
    registeredCallbacks.clear()
}

private fun registerCallback(
    app: Application,
    cb: Application.ActivityLifecycleCallbacks
) {
    app.registerActivityLifecycleCallbacks(cb)
    val list = registeredCallbacks.getOrPut(app) { mutableListOf() }
    synchronized(list) { list.add(cb) }
}

fun benchmarkScreen(screenName: String): () -> Unit {
    val title = "Screen: $screenName"
    DevConnect.benchmarkStart(title)
    DevConnect.benchmarkStep(title)

    val stopped = AtomicBoolean(false)
    val handler = Handler(Looper.getMainLooper())

    // Triple post for layout stability (matches Flutter/RN pattern)
    handler.post {
        DevConnect.benchmarkStep(title)
        handler.post {
            handler.post {
                if (stopped.compareAndSet(false, true)) {
                    DevConnect.benchmarkStop(title)
                }
            }
        }
    }

    return {
        if (stopped.compareAndSet(false, true)) {
            DevConnect.benchmarkStop(title)
        }
    }
}

suspend fun <T> benchmarkAsync(title: String, block: suspend () -> T): T {
    DevConnect.benchmarkStart(title)
    DevConnect.benchmarkStep(title)
    return try {
        val result = block()
        DevConnect.benchmarkStep(title)
        DevConnect.benchmarkStop(title)
        result
    } catch (e: Exception) {
        DevConnect.benchmarkStep(title)
        DevConnect.benchmarkStop(title)
        throw e
    }
}
