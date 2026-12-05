#if canImport(DevConnectSignals)
import DevConnectSignals
#endif
import Foundation

/// Writes a crash to a file while it happens (an uncaught Objective-C exception
/// or a fatal signal, see DevConnectSignals) and turns last runs' files into
/// `client:crash` reports once a desktop is connected.
enum CrashReporter {
    struct Report {
        let file: URL
        let payload: [String: Any]
    }

    static let directory: URL = {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return caches.appendingPathComponent("DevConnect/Crashes", isDirectory: true)
    }()

    private static var installed = false
    private static var previousHandler: (@convention(c) (NSException) -> Void)?

    /// Sets the last run's crash aside for reporting, then installs the handlers. Once per process.
    static func install() {
        guard !installed else { return }
        installed = true
        collect()
        previousHandler = NSGetUncaughtExceptionHandler()
        NSSetUncaughtExceptionHandler { exception in
            CrashReporter.writeException(
                name: exception.name.rawValue, reason: exception.reason, stack: exception.callStackSymbols
            )
            CrashReporter.previousHandler?(exception)
        }
        currentFile(in: directory).path.withCString { dc_signals_install($0) }
    }

    static func currentFile(in directory: URL) -> URL {
        directory.appendingPathComponent("current.crash")
    }

    static func writeException(name: String, reason: String?, stack: [String], in directory: URL = directory) {
        let record: [String: Any] = [
            "kind": "exception", "name": name, "reason": reason ?? "", "stack": stack,
            "time": Date().timeIntervalSince1970,
        ]
        guard let text = encodeJSON(record) else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: currentFile(in: directory).path, contents: Data(text.utf8))
    }

    /// Moves the record a crash left behind to a pending file, which stays until reported.
    static func collect(in directory: URL = directory) {
        let current = currentFile(in: directory)
        guard FileManager.default.fileExists(atPath: current.path) else {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            return
        }
        let pending = directory.appendingPathComponent("pending-\(Int64(Date().timeIntervalSince1970 * 1000))-\(UUID().uuidString).crash")
        try? FileManager.default.moveItem(at: current, to: pending)
    }

    static func pendingReports(in directory: URL = directory) -> [Report] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return files
            .filter { $0.lastPathComponent.hasPrefix("pending-") }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .compactMap { file in
                guard let text = try? String(contentsOf: file, encoding: .utf8), let payload = parse(text) else {
                    try? FileManager.default.removeItem(at: file)
                    return nil
                }
                return Report(file: file, payload: payload)
            }
    }

    static func remove(_ report: Report) {
        try? FileManager.default.removeItem(at: report.file)
    }

    /// A record as a `client:crash` payload: JSON for an exception, `key=value`
    /// lines and return addresses for a signal.
    static func parse(_ text: String) -> [String: Any]? {
        if let record = decodeJSON(text), record["kind"] as? String == "exception" {
            let name = record["name"] as? String ?? "NSException"
            let reason = record["reason"] as? String ?? ""
            let time = record["time"] as? Double ?? 0
            return [
                "platform": "ios",
                "severity": "fatal",
                "message": reason.isEmpty ? name : "\(name): \(reason)",
                "stackTrace": (record["stack"] as? [String] ?? []).joined(separator: "\n"),
                "source": "uncaught_exception",
                "metadata": ["exceptionName": name, "crashedAt": Int64(time * 1000)],
            ]
        }
        var signal = 0
        var time = 0
        var frames: [String] = []
        for line in text.split(separator: "\n") {
            if line.hasPrefix("signal=") {
                signal = Int(line.dropFirst(7)) ?? 0
            } else if line.hasPrefix("time=") {
                time = Int(line.dropFirst(5)) ?? 0
            } else if line.hasPrefix("0x") {
                frames.append(String(line))
            }
        }
        guard signal > 0 else { return nil }
        let name = signalNames[signal] ?? "signal"
        return [
            "platform": "ios",
            "severity": "crash",
            "message": "Fatal signal \(name) (\(signal))",
            "stackTrace": frames.joined(separator: "\n"),
            "source": "signal",
            "metadata": ["signal": signal, "signalName": name, "crashedAt": Int64(time) * 1000],
        ]
    }

    private static let signalNames: [Int: String] = [
        Int(SIGABRT): "SIGABRT", Int(SIGBUS): "SIGBUS", Int(SIGFPE): "SIGFPE", Int(SIGILL): "SIGILL",
        Int(SIGSEGV): "SIGSEGV", Int(SIGSYS): "SIGSYS", Int(SIGTRAP): "SIGTRAP",
    ]
}
