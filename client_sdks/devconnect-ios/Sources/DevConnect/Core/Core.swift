import Foundation
#if canImport(UIKit)
import UIKit
#endif

/// A started DevConnect: the connection, what its session allows, and the
/// monitors it runs. One at a time, reached through [shared].
final class Core {
    private static let lock = NSLock()
    private static var current: Core?

    static var shared: Core? {
        lock.lock()
        defer { lock.unlock() }
        return current
    }

    let queue = DispatchQueue(label: "com.devconnect.core")
    let options: DevConnectOptions
    let identity: Identity
    let client: Client
    private let connection: Connection
    private var observers: [NSObjectProtocol] = []
    private var background = false
    private var monitor: PerformanceMonitor?

    private let stateLock = NSLock()
    private var trusted = false
    private var effectiveDeviceId: String?

    /// The session is up and trusted (any thread).
    var sessionTrusted: Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return trusted
    }

    /// This device's ids, as mock rule scopes may name it (any thread).
    var deviceIds: Set<String> {
        stateLock.lock()
        defer { stateLock.unlock() }
        return Set([identity.deviceId] + (effectiveDeviceId.map { [$0] } ?? []))
    }

    private init(identity: Identity, deviceInfo: [String: Any], host: String?, port: Int,
                 pairingCode: String?, options: DevConnectOptions) {
        self.identity = identity
        self.options = options
        client = Client(deviceId: identity.deviceId, deviceInfo: deviceInfo, pairingCode: pairingCode)
        connection = Connection(queue: queue, client: client, host: host, port: port)
        client.schedule = { [queue] delay, block in queue.asyncAfter(deadline: .now() + delay, execute: block) }
        client.onCommand = { [weak self] type, payload, correlationId in
            self?.handle(type, payload, correlationId)
        }
        connection.isBackground = { [weak self] in self?.background ?? false }
        connection.onEstablished = { [weak self] _ in self?.established() }
        connection.onClosed = { [weak self] in self?.closed() }
    }

    static func start(appName: String, appVersion: String, versionCode: String?, host: String?, port: Int,
                      pairingCode: String?, options: DevConnectOptions) {
        stop()
        let identity = Thread.isMainThread ? Identity.current() : DispatchQueue.main.sync { Identity.current() }
        let core = Core(
            identity: identity,
            deviceInfo: identity.deviceInfo(appName: appName, appVersion: appVersion, versionCode: versionCode),
            host: host, port: port, pairingCode: pairingCode, options: options
        )
        lock.lock()
        current = core
        lock.unlock()
        if options.crashReporting { CrashReporter.install() }
        if options.captureStdio { StdioCapture.start() }
        if options.performanceMonitor {
            core.monitor = PerformanceMonitor()
            core.monitor?.start()
        }
        core.observeAppState()
        core.connection.start()
    }

    static func stop() {
        lock.lock()
        let core = current
        current = nil
        lock.unlock()
        guard let core else { return }
        core.connection.stop()
        core.monitor?.stop()
        core.observers.forEach(NotificationCenter.default.removeObserver)
        StdioCapture.stop()
        core.closed()
    }

    /// Queues a message for the desktop; encoded on the caller's thread.
    func send(_ type: String, _ payload: [String: Any], correlationId: String? = nil) {
        guard let text = envelope(type: type, deviceId: identity.deviceId, payload: payload, correlationId: correlationId) else { return }
        queue.async { self.client.enqueue(type: type, text: text) }
    }

    /// The session came up (core queue): announce commands, report crashes.
    private func established() {
        stateLock.lock()
        trusted = client.trusted
        effectiveDeviceId = client.effectiveDeviceId
        stateLock.unlock()
        announceCommands()
        for crash in CrashReporter.pendingReports() {
            var payload = crash.payload
            payload["deviceInfo"] = payload["deviceInfo"] ?? identity.summary
            send("client:crash", payload)
            CrashReporter.remove(crash)
        }
    }

    /// The session ended: what the desktop set for it ends too.
    private func closed() {
        stateLock.lock()
        trusted = false
        stateLock.unlock()
        MockRules.shared.clear()
        Breakpoints.shared.reset()
        NetworkCapture.conditions = (0, false)
    }

    func announceCommands() {
        send("client:custom:commands", ["commands": Registry.commandNames()])
    }

    private func observeAppState() {
        #if canImport(UIKit) && !os(watchOS)
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: nil) { [weak self] _ in
                guard let self else { return }
                self.queue.async { self.background = true }
            },
            center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: nil) { [weak self] _ in
                guard let self else { return }
                self.queue.async { self.background = false }
            },
        ]
        #endif
    }
}

/// What the app registered for the desktop to use: custom commands, stores and
/// databases. Kept apart from [Core] so it survives restarts (any thread).
enum Registry {
    typealias Command = ([String: Any]?) throws -> Any?

    private static let lock = NSLock()
    private static var commands: [String: Command] = [:]
    private static var storages: [String: StorageAdapter] = [:]
    private static var databases: [String: String] = [:]

    static func setCommand(_ name: String, _ handler: @escaping Command) {
        locked { commands[name] = handler }
    }

    static func command(_ name: String) -> Command? {
        locked { commands[name] }
    }

    static func commandNames() -> [String] {
        locked { commands.keys.sorted() }
    }

    static func setStorage(_ storageType: String, _ adapter: StorageAdapter) {
        locked { storages[storageType] = adapter }
    }

    static func storageList() -> [(String, StorageAdapter)] {
        locked { storages.sorted { $0.key < $1.key }.map { ($0.key, $0.value) } }
    }

    static func setDatabase(_ name: String, path: String) {
        locked { databases[name] = path }
    }

    static func databaseList() -> [(name: String, path: String)] {
        locked { databases.sorted { $0.key < $1.key }.map { ($0.key, $0.value) } }
    }

    private static func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }
}
