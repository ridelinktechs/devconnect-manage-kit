import Foundation

/// What DevConnect captures beyond the basics, passed to `DevConnect.start`.
public struct DevConnectOptions {
    /// Also send stdout and stderr (`print`, `NSLog`) to the desktop's Console.
    /// They still reach the original streams (Xcode's console).
    public var captureStdio: Bool

    /// Report FPS, memory and CPU every few seconds.
    public var performanceMonitor: Bool

    /// Record crashes (uncaught exceptions, fatal signals) to a file and report
    /// them as `client:crash` on the next connection.
    public var crashReporting: Bool

    /// Captured text bodies are cut to this many bytes (`bodyTruncated: true`).
    public var maxBodyBytes: Int

    /// How long a request waits at a breakpoint before it goes on unmodified.
    public var breakpointTimeoutMs: Int

    public init(
        captureStdio: Bool = false,
        performanceMonitor: Bool = true,
        crashReporting: Bool = true,
        maxBodyBytes: Int = 256 * 1024,
        breakpointTimeoutMs: Int = 60_000
    ) {
        self.captureStdio = captureStdio
        self.performanceMonitor = performanceMonitor
        self.crashReporting = crashReporting
        self.maxBodyBytes = maxBodyBytes
        self.breakpointTimeoutMs = breakpointTimeoutMs
    }
}
