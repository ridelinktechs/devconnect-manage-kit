package logcat.v2

// The shape of square/logcat 0.2+'s API (loggers side by side), for DevConnectLogcatInterceptor's tests.

enum class LogPriority { VERBOSE, DEBUG, INFO, WARN, ERROR, ASSERT }

interface LogcatLogger {
    fun isLoggable(priority: LogPriority) = true

    fun isLoggable(priority: LogPriority, tag: String) = isLoggable(priority)

    fun log(priority: LogPriority, tag: String, message: String)

    companion object {
        @JvmStatic
        val loggers: MutableList<LogcatLogger> = java.util.concurrent.CopyOnWriteArrayList()

        /** Calls to [install]: past the first, 0.2+ prints a stack trace for each. */
        @Volatile
        var installs = 0
            private set

        @JvmStatic
        val isInstalled: Boolean
            get() = installs > 0

        @JvmStatic
        fun install() {
            installs++
        }

        /** The single logger 0.1 code sees: every logger of [loggers] that wants the log. */
        val logger: LogcatLogger
            get() = object : LogcatLogger {
                private lateinit var wanting: List<LogcatLogger>

                override fun isLoggable(priority: LogPriority, tag: String): Boolean {
                    wanting = loggers.filter { it.isLoggable(priority, tag) }
                    return wanting.isNotEmpty()
                }

                override fun log(priority: LogPriority, tag: String, message: String) {
                    for (logger in wanting) logger.log(priority, tag, message)
                }
            }

        fun install(logger: LogcatLogger) {
            install()
            loggers += logger
        }
    }
}

/** What 0.2+'s `logcat(tag) {}` does: each logger that wants the log gets it. */
fun logcat(tag: String, priority: LogPriority, message: () -> String) {
    if (!LogcatLogger.isInstalled) return
    val wanting = LogcatLogger.loggers.filter { it.isLoggable(priority, tag) }
    if (wanting.isEmpty()) return
    val text = message()
    for (logger in wanting) logger.log(priority, tag, text)
}
