package com.devconnect.plugins

import com.devconnect.DevConnect
import com.devconnect.core.CrashStore

/**
 * Native crash handler bridge.
 *
 * Loads `libdc-native.so` and installs its `sigaction` handlers for
 * SIGSEGV, SIGABRT, SIGBUS, SIGILL, SIGFPE, SIGSYS and SIGTRAP
 * ([signal_handler.cpp]). A crash is written to a file while the process
 * dies; the next launch reports it as `client:crash` once a desktop is
 * connected. The handlers that were there before (debuggerd, Crashlytics,
 * Sentry) still run, so the tombstone and the system dialog are unchanged.
 *
 * `DevConnect.init` calls [start] (through the error monitor). It does
 * nothing while DevConnect is disabled, before init, or without the
 * native library (JVM unit tests, an AAR built without the .so files).
 */
object NativeCrashHandler {

    @Volatile private var installed = false

    /** Installs the handlers. Idempotent. */
    @Synchronized
    fun start() {
        if (!DevConnect.isActive || installed) return
        val path = CrashStore.nativePath() ?: return
        try {
            System.loadLibrary("dc-native")
            nativeInstall(path)
            installed = true
        } catch (_: UnsatisfiedLinkError) {
            // No native library here: the rest of the SDK still works.
        }
    }

    /** Puts back the handlers that were there before [start]. */
    @Synchronized
    fun stop() {
        if (!installed) return
        installed = false
        try {
            nativeUninstall()
        } catch (_: Throwable) {
            // Never throw from stop().
        }
    }

    /** Native impl: `cpp/signal_handler.cpp`. [path] is where a crash is written. */
    @JvmStatic
    private external fun nativeInstall(path: String)

    @JvmStatic
    private external fun nativeUninstall()
}
