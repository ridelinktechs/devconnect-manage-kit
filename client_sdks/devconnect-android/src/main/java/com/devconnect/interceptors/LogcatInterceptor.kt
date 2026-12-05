package com.devconnect.interceptors

import com.devconnect.DevConnect

/**
 * Square Logcat integration - captures logs from logcat {} calls.
 *
 * Integrates with Square's Logcat library (https://github.com/square/logcat).
 *
 * Usage:
 * ```kotlin
 * // In Application.onCreate():
 * DevConnectLogcatInterceptor.install()
 *
 * // Now all logcat {} calls are captured by DevConnect:
 * logcat { "User logged in" }
 * logcat(LogPriority.WARN) { "Token expiring soon" }
 * ```
 *
 * This works by adding a LogcatLogger that sends logs to DevConnect, next
 * to the app's own loggers (logcat 0.2+), or around the one installed (0.1).
 *
 * Since Square Logcat is not a hard dependency, this uses reflection to
 * avoid compile-time coupling. Make sure you have `com.squareup.logcat:logcat`
 * on your classpath.
 */
object DevConnectLogcatInterceptor {

    private const val TAG = "LogcatInterceptor"
    private var installed = false

    /**
     * Install the DevConnect logcat interceptor.
     *
     * This patches Square Logcat's logger to forward all log messages
     * to DevConnect in addition to the standard Android logcat output.
     *
     * ```kotlin
     * DevConnectLogcatInterceptor.install()
     * ```
     *
     * Safe to call multiple times - subsequent calls are no-ops. Call it
     * after `DevConnect.init`: while DevConnect is disabled it does nothing.
     */
    fun install() {
        if (installed || !DevConnect.isActive) return
        installed = true

        try {
            installViaReflection()
        } catch (e: Exception) {
            DevConnect.sendLog(
                "warn",
                "Failed to install Logcat interceptor: ${e.message}. " +
                    "Make sure com.squareup.logcat:logcat is on your classpath.",
                TAG,
                e.stackTraceToString()
            )
        }
    }

    private fun installViaReflection() = installInto(Class.forName("logcat.LogcatLogger"))

    /**
     * Hooks DevConnect into square/logcat's [loggerInterface]: logcat 0.2+
     * keeps a list of loggers, so DevConnect joins it and the app's own print
     * as before; 0.1 has one logger, which DevConnect wraps and forwards to.
     */
    internal fun installInto(loggerInterface: Class<*>) {
        val companion = loggerInterface.getDeclaredField("Companion").apply { isAccessible = true }.get(null)
        val methods = companion.javaClass.methods
        @Suppress("UNCHECKED_CAST")
        val loggers = methods.firstOrNull { it.name == "getLoggers" && it.parameterCount == 0 }
            ?.invoke(companion) as? MutableList<Any>
        val previous = if (loggers != null) null else methods
            .firstOrNull { it.name == "getLogger" && it.parameterCount == 0 }
            ?.let { runCatching { it.invoke(companion) }.getOrNull() }
        val isLoggable = loggerInterface.methods.firstOrNull { it.name == "isLoggable" }

        val proxy = java.lang.reflect.Proxy.newProxyInstance(
            loggerInterface.classLoader,
            arrayOf(loggerInterface)
        ) { self, method, args ->
            when (method.name) {
                // logcat {} asks first; a null here was an NPE in every call.
                "isLoggable" -> true
                "log" -> {
                    if (args != null && args.size >= 3) {
                        if (loggers == null) forward(previous, isLoggable, method, args)
                        else DevConnect.sendLog(mapPriorityToLevel(args[0]), args[2] as? String ?: "", args[1] as? String ?: "Logcat")
                    }
                    null
                }
                "equals" -> self === args?.firstOrNull()
                "hashCode" -> System.identityHashCode(self)
                "toString" -> "DevConnectLogcatLogger(previous=$previous)"
                else -> defaultValue(method.returnType)
            }
        }

        if (loggers == null) {
            methods.first { it.name == "install" && it.parameterCount == 1 }.invoke(companion, proxy)
        } else {
            if (methods.firstOrNull { it.name == "isInstalled" && it.parameterCount == 0 }?.invoke(companion) != true) {
                methods.first { it.name == "install" && it.parameterCount == 0 }.invoke(companion)
            }
            loggers.add(proxy)
        }

        DevConnect.sendLog("info", "DevConnect Logcat interceptor installed", TAG)
    }

    /** Sends one logcat {} call to DevConnect, then to [previous] if it takes it, else to Android's Log. */
    private fun forward(
        previous: Any?,
        isLoggable: java.lang.reflect.Method?,
        log: java.lang.reflect.Method,
        args: Array<out Any?>,
    ) {
        val priority = args[0]
        val tag = args[1] as? String ?: "Logcat"
        val message = args[2] as? String ?: ""
        val level = mapPriorityToLevel(priority)
        DevConnect.sendLog(level, message, tag)

        val handled = previous != null && try {
            val wanted = isLoggable == null ||
                isLoggable.invoke(previous, *args.take(isLoggable.parameterCount).toTypedArray()) == true
            if (wanted) log.invoke(previous, *args)
            wanted
        } catch (_: Exception) {
            false // a misbehaving custom logger must not crash the app
        }
        if (!handled) logToAndroid(level, tag, message)
    }

    /** What a proxied method we don't know returns: a primitive can't be null. */
    private fun defaultValue(type: Class<*>): Any? = when (type) {
        java.lang.Boolean.TYPE -> false
        Integer.TYPE -> 0
        java.lang.Long.TYPE -> 0L
        else -> null
    }

    /**
     * Manually forward a log message captured from logcat {} to DevConnect.
     *
     * Use this as a fallback if reflection-based installation fails:
     * ```kotlin
     * // In your custom LogcatLogger:
     * class MyLogger : LogcatLogger {
     *     override fun log(priority: LogPriority, tag: String, message: String) {
     *         Log.println(priority.priorityInt, tag, message)
     *         DevConnectLogcatInterceptor.forwardLog(priority.name, tag, message)
     *     }
     * }
     * ```
     */
    fun forwardLog(priority: String, tag: String, message: String) {
        val level = when (priority.uppercase()) {
            "VERBOSE", "DEBUG" -> "debug"
            "INFO" -> "info"
            "WARN" -> "warn"
            "ERROR", "ASSERT" -> "error"
            else -> "debug"
        }
        DevConnect.sendLog(level, message, tag)
    }

    private fun mapPriorityToLevel(priority: Any?): String {
        val name = try {
            // LogPriority is an enum, get its name
            priority?.javaClass?.getMethod("name")?.invoke(priority) as? String
        } catch (_: Exception) {
            null
        }

        return when (name?.uppercase()) {
            "VERBOSE", "DEBUG" -> "debug"
            "INFO" -> "info"
            "WARN" -> "warn"
            "ERROR", "ASSERT" -> "error"
            else -> "debug"
        }
    }

    private fun logToAndroid(level: String, tag: String, message: String) {
        try {
            when (level) {
                "debug" -> android.util.Log.d(tag, message)
                "info" -> android.util.Log.i(tag, message)
                "warn" -> android.util.Log.w(tag, message)
                "error" -> android.util.Log.e(tag, message)
                else -> android.util.Log.d(tag, message)
            }
        } catch (_: Exception) {}
    }
}
