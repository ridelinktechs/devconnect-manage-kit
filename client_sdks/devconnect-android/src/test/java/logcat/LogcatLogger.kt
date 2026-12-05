package logcat

// The shape of square/logcat's API, for DevConnectLogcatInterceptor's tests.

enum class LogPriority { VERBOSE, DEBUG, INFO, WARN, ERROR, ASSERT }

interface LogcatLogger {
    fun isLoggable(priority: LogPriority): Boolean = true

    fun log(priority: LogPriority, tag: String, message: String)

    companion object {
        @Volatile
        var logger: LogcatLogger = NoLog
            private set

        fun install(logger: LogcatLogger) {
            this.logger = logger
        }
    }

    object NoLog : LogcatLogger {
        override fun isLoggable(priority: LogPriority) = false

        override fun log(priority: LogPriority, tag: String, message: String) = error("Should never receive any log")
    }
}

/** What square/logcat's `logcat {}` does: ask first, then log. */
inline fun logcat(priority: LogPriority, tag: String, message: () -> String) {
    LogcatLogger.logger.let { if (it.isLoggable(priority)) it.log(priority, tag, message()) }
}
