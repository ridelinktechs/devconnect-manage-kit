import Foundation

/// What the app reports to the desktop. Every call is a no-op unless DevConnect is started.
extension DevConnect {
    // MARK: Logs

    /// An info log.
    public static func log(_ message: String, tag: String? = nil, metadata: [String: Any]? = nil) {
        sendLog("info", message, tag, metadata)
    }

    public static func debug(_ message: String, tag: String? = nil, metadata: [String: Any]? = nil) {
        sendLog("debug", message, tag, metadata)
    }

    public static func info(_ message: String, tag: String? = nil, metadata: [String: Any]? = nil) {
        sendLog("info", message, tag, metadata)
    }

    public static func warn(_ message: String, tag: String? = nil, metadata: [String: Any]? = nil) {
        sendLog("warn", message, tag, metadata)
    }

    public static func error(_ message: String, tag: String? = nil, metadata: [String: Any]? = nil) {
        sendLog("error", message, tag, metadata)
    }

    private static func sendLog(_ level: String, _ message: String, _ tag: String?, _ metadata: [String: Any]?) {
        var payload: [String: Any] = ["level": level, "message": message]
        if let tag { payload["tag"] = tag }
        if let metadata { payload["metadata"] = metadata }
        Core.shared?.send("client:log", payload)
    }

    // MARK: Errors

    /// Reports a handled error to the desktop's Errors page.
    public static func reportError(_ error: Error, metadata: [String: Any]? = nil) {
        guard let core = Core.shared else { return }
        let nsError = error as NSError
        var details: [String: Any] = ["type": "\(type(of: error))", "domain": nsError.domain, "code": nsError.code]
        details.merge(metadata ?? [:]) { $1 }
        core.send("client:error", [
            "platform": "ios",
            "severity": "error",
            "message": error.localizedDescription,
            "stackTrace": Thread.callStackSymbols.dropFirst().joined(separator: "\n"),
            "source": "reported",
            "deviceInfo": core.identity.summary,
            "metadata": details,
        ])
    }

    // MARK: State

    public static func reportStateChange(
        stateManager: String = "custom",
        action: String,
        previousState: [String: Any]? = nil,
        nextState: [String: Any]? = nil
    ) {
        var payload: [String: Any] = ["stateManager": stateManager, "action": action]
        if let previousState { payload["previousState"] = previousState }
        if let nextState { payload["nextState"] = nextState }
        Core.shared?.send("client:state:change", payload)
    }

    // MARK: Display and async operations

    /// Shows [value] on the desktop's Display page under [name].
    public static func display(
        _ name: String, value: Any? = nil, preview: String? = nil, image: String? = nil, metadata: [String: Any]? = nil
    ) {
        var payload: [String: Any] = ["name": name]
        if let value { payload["value"] = value }
        if let preview { payload["preview"] = preview }
        if let image { payload["image"] = image }
        if let metadata { payload["metadata"] = metadata }
        Core.shared?.send("client:display", payload)
    }

    /// [status] is `start`, `resolve` or `reject`; [operationType] e.g. `async_task` or `background_job`.
    public static func reportAsyncOperation(
        operationType: String = "async_task",
        description: String,
        status: String,
        duration: Int? = nil,
        error: String? = nil,
        result: Any? = nil,
        metadata: [String: Any]? = nil
    ) {
        var payload: [String: Any] = ["operationType": operationType, "description": description, "status": status]
        if let duration { payload["duration"] = duration }
        if let error { payload["error"] = error }
        if let result { payload["result"] = result }
        if let metadata { payload["metadata"] = metadata }
        Core.shared?.send("client:async:operation", payload)
    }

    // MARK: Benchmarks

    private static let benchmarkLock = NSLock()
    private static var benchmarks: [String: (id: String, start: Int64, steps: [[String: Any]])] = [:]

    public static func benchmarkStart(_ title: String) {
        guard Core.shared != nil else { return }
        benchmarkLock.lock()
        benchmarks[title] = (UUID().uuidString, nowMs(), [])
        benchmarkLock.unlock()
    }

    /// Marks a step of benchmark [title]; [step] names it (default `step N`).
    public static func benchmarkStep(_ title: String, _ step: String? = nil) {
        benchmarkLock.lock()
        guard var benchmark = benchmarks[title] else {
            benchmarkLock.unlock()
            return
        }
        let now = nowMs()
        let previous = benchmark.steps.last?["timestamp"] as? Int64 ?? benchmark.start
        let entry: [String: Any] = [
            "title": step ?? "step \(benchmark.steps.count + 1)", "timestamp": now, "delta": now - previous,
        ]
        benchmark.steps.append(entry)
        benchmarks[title] = benchmark
        benchmarkLock.unlock()
        Core.shared?.send("client:benchmark:step", entry.merging(["benchmarkId": benchmark.id]) { $1 })
    }

    public static func benchmarkStop(_ title: String) {
        benchmarkLock.lock()
        let benchmark = benchmarks.removeValue(forKey: title)
        benchmarkLock.unlock()
        guard let benchmark else { return }
        let end = nowMs()
        Core.shared?.send("client:benchmark", [
            "id": benchmark.id, "title": title, "startTime": benchmark.start, "endTime": end,
            "duration": end - benchmark.start, "steps": benchmark.steps,
        ])
    }

    // MARK: Performance and leaks

    /// [metricType] is a known type (`fps`, `memory_usage`, `cpu_usage`,
    /// `jank_frame`, …); anything else shows as a custom metric named by [label].
    public static func reportPerformanceMetric(
        _ metricType: String, value: Double, label: String? = nil, metadata: [String: Any]? = nil
    ) {
        var payload: [String: Any] = ["metricType": metricType, "value": value]
        if let label { payload["label"] = label }
        if let metadata { payload["metadata"] = metadata }
        Core.shared?.send("client:performance:metric", payload)
    }

    /// [leakType]: `undisposed_controller`, `undisposed_stream`, `undisposed_timer`,
    /// `widget_leak`, `growing_collection` or `custom`; [severity]: `info`, `warning` or `critical`.
    public static func reportMemoryLeak(
        leakType: String = "custom",
        severity: String = "warning",
        objectName: String,
        detail: String? = nil,
        retainedSizeBytes: Int? = nil,
        stackTrace: String? = nil,
        metadata: [String: Any]? = nil
    ) {
        var payload: [String: Any] = ["leakType": leakType, "severity": severity, "objectName": objectName]
        if let detail { payload["detail"] = detail }
        if let retainedSizeBytes { payload["retainedSizeBytes"] = retainedSizeBytes }
        if let stackTrace { payload["stackTrace"] = stackTrace }
        if let metadata { payload["metadata"] = metadata }
        Core.shared?.send("client:memory:leak", payload)
    }

    // MARK: Storage

    /// [operation]: `read`, `write`, `delete` or `clear`. Secure storage
    /// (`secure_storage`, `keychain`, `encrypted_storage`) values are sent as `***`.
    public static func reportStorageOperation(storageType: String, key: String, value: Any? = nil, operation: String) {
        var payload: [String: Any] = ["storageType": storageType, "key": key, "operation": operation]
        if isSecureStorage(storageType) {
            if value != nil || operation == "read" || operation == "write" { payload["value"] = "***" }
        } else if let value {
            payload["value"] = value
        }
        Core.shared?.send("client:storage:operation", payload)
    }

    /// A Keychain-like store (any `:<store>` suffix): its values are only ever sent as `***`.
    static func isSecureStorage(_ storageType: String) -> Bool {
        secureStorageTypes.contains(storageType.split(separator: ":").first.map { $0.lowercased() } ?? "")
    }

    private static let secureStorageTypes: Set<String> = [
        "secure_storage", "securestorage", "keychain", "encrypted_storage", "encryptedstorage",
    ]
}
