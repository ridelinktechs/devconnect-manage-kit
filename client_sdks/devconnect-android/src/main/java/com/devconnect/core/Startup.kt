package com.devconnect.core

import com.devconnect.DevConnect
import com.devconnect.client.WebSocketClient
import com.devconnect.interceptors.DevConnectURLStreamHandlerFactory

/** The steps behind [DevConnect.init] and [DevConnect.installForApp]: attach to the app, then connect. */
internal object Startup {
    fun attach(context: Any) {
        // Defence-in-depth: warn (not abort) when DevConnect is enabled in
        // a non-debuggable build. The SDK captures network requests,
        // headers (incl. Authorization), and request bodies that may
        // contain OAuth tokens — production releases should pass
        // `enabled = BuildConfig.DEBUG`.
        try {
            // `context` is typed `Any` so cross-platform call sites can
            // pass a non-Android context. Smart-cast to a real Context
            // before accessing platform-specific members.
            val ctx = context as? android.content.Context
            val app = ctx?.applicationContext as? android.app.Application
            if (app != null &&
                (app.getApplicationInfo().flags and android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE) == 0
            ) {
                android.util.Log.w(
                    "DevConnect",
                    "DevConnect.init called with enabled=true in a non-debuggable build. " +
                        "Captured traffic (incl. Authorization headers) will be sent in cleartext " +
                        "to the LAN-connected desktop. Pass `enabled = BuildConfig.DEBUG` in release."
                )
            }
        } catch (_: Exception) {}

        // Save context for SharedPreferences. We require a real Context so
        // deviceId derivation never falls through to the Build.FINGERPRINT
        // privacy leak (M4).
        if (context is android.content.Context) {
            DevConnect.appContext = context.applicationContext
            // `context` is smart-cast to non-null inside this branch;
            // pass the applicationContext directly so installActivity-
            // // LifecycleTracker (which expects a non-null Context) doesn't
            // receive the nullable `appContext` field.
            AppLifecycle.installActivityLifecycleTracker(context.applicationContext)
        } else {
            throw IllegalArgumentException(
                "DevConnect.init requires an android.content.Context as the first argument"
            )
        }
    }

    /**
     * This process's name when it isn't the app's main one, else null. A
     * secondary process runs Application.onCreate too: connecting from it
     * as the same device kicked the main process off the desktop.
     */
    fun secondaryProcessName(context: android.content.Context): String? {
        val name = try {
            if (android.os.Build.VERSION.SDK_INT >= 28) {
                android.app.Application.getProcessName()
            } else {
                java.io.File("/proc/self/cmdline").readText().substringBefore('\u0000').trim()
            }
        } catch (_: Exception) {
            null
        }
        return name?.takeIf { it.isNotEmpty() && it != context.packageName }
    }

    /**
     * Starts the monitors, then the connection: the client exists from here
     * on (finding the desktop is its job), so nothing captured from now on
     * waits in the pre-init queue.
     */
    fun start(
        context: Any,
        appName: String,
        appVersion: String,
        versionCode: String?,
        host: String?,
        port: Int,
        pairingCode: String?,
        autoInterceptLogs: Boolean,
        autoInterceptHttp: Boolean,
        autoPerformance: Boolean,
        autoMemoryLeak: Boolean,
        autoBenchmark: Boolean,
        autoAnrWatchdog: Boolean,
        autoViewModelDiscovery: Boolean,
    ) {
        // Disconnect old client to prevent orphaned connections
        DevConnect.client?.disconnect()

        // Crash handlers first: a crash from here on is kept and reported.
        if (context is android.content.Context) CrashStore.init(context)
        if (autoAnrWatchdog && context is android.content.Context) {
            com.devconnect.plugins.ErrorMonitor.start(context)
        }

        val client = WebSocketClient(
            host = host,
            port = port,
            deviceId = DevConnect.deviceId,
            appName = appName,
            appVersion = appVersion,
            versionCode = versionCode,
            pairingCode = pairingCode,
            discover = if (host == null) { rejected, full -> HostDiscovery.find(port, rejected, full) } else null,
        )
        client.onConnected = { connectedHost, machineId ->
            // The next launch tries this desktop first, if it still answers with this machineId.
            if (host == null && machineId != null) HostDiscovery.saveHostCache(connectedHost, port, machineId)
            DesktopCommands.announceCommands()
            CrashStore.sendPending()
        }
        client.onDisconnected = {
            DevConnect.networkLatencyMs = 0
            DevConnect.networkOffline = false
            com.devconnect.interceptors.MockRuleStore.clearDesktopRules()
            com.devconnect.interceptors.Breakpoints.reset()
        }
        client.onServerMessage = { type, json -> DesktopCommands.handle(type, json) }
        DevConnect.client = client

        // Hold the lock [send] uses so a late interceptor can't enqueue between our drain and clear.
        synchronized(DevConnect.preInitQueue) {
            for ((_, message) in DevConnect.preInitQueue) {
                runCatching { client.send(message.put("deviceId", DevConnect.deviceId).toString()) }
            }
            DevConnect.preInitQueue.clear()
        }

        if (autoInterceptLogs) {
            com.devconnect.interceptors.DevConnectLogInterceptor.interceptSystemOut()
        }
        if (autoInterceptHttp) {
            DevConnectURLStreamHandlerFactory.install()
        }
        if (autoPerformance) {
            com.devconnect.plugins.startPerformanceMonitor(context)
        }
        if (autoMemoryLeak) {
            com.devconnect.plugins.startMemoryLeakDetector(context)
        }
        if (autoBenchmark) {
            com.devconnect.plugins.setupAppBenchmark(context)
        }
        if (autoViewModelDiscovery) {
            com.devconnect.plugins.ViewModelAutoDiscoverer.start(context)
        }

        client.connect()
    }

    fun installForApp(
        context: Any,
        appName: String,
        appVersion: String,
        host: String?,
        port: Int,
        enabled: Boolean,
        versionCode: String?,
        pairingCode: String?,
    ) {
        DevConnect.init(
            context = context,
            appName = appName,
            appVersion = appVersion,
            host = host,
            port = port,
            enabled = enabled,
            versionCode = versionCode,
            pairingCode = pairingCode,
            autoInterceptLogs = true,
            autoInterceptHttp = true,
            autoPerformance = true,
            autoMemoryLeak = true,
            autoBenchmark = true,
            autoAnrWatchdog = true,
            autoViewModelDiscovery = true,
        )

        if (enabled) {
            val cl = context::class.java.classLoader
            val hasOkHttp = try {
                cl.loadClass("okhttp3.OkHttpClient") != null
            } catch (_: ClassNotFoundException) { false }

            val hasTimber = try {
                cl.loadClass("timber.log.Timber") != null
            } catch (_: ClassNotFoundException) { false }

            if (hasOkHttp) {
                android.util.Log.i(
                    "DevConnect",
                    "Detected OkHttp on classpath. To capture network traffic, " +
                        "add `DevConnect.okHttpInterceptor()` to your OkHttpClient.Builder(). " +
                        "See README 'Wiring OkHttp / Retrofit'."
                )
            }
            if (hasTimber) {
                android.util.Log.i(
                    "DevConnect",
                    "Detected Timber on classpath. To capture Timber logs, plant a Tree " +
                        "that calls `DevConnect.sendLog(...)`. See README 'Wiring Timber'."
                )
            }
        }
    }
}
