import Foundation

/// Connects an iOS app to the DevConnect Manage Tool desktop app: logs,
/// network, state, storage, databases, crashes, performance and layout.
///
/// Nothing runs until `start` is called with `enabled` true, which is the
/// default only in builds compiled with `DEBUG`:
/// ```swift
/// DevConnect.start(appName: "MyApp")
/// DevConnect.enableNetworkCapture()
/// ```
public enum DevConnect {
    /// The version this SDK reports in the handshake.
    public static let sdkVersion = Identity.sdkVersion

    /// True when this SDK was compiled with `DEBUG`: `start`'s default for `enabled`.
    public static let isDebugBuild: Bool = {
        #if DEBUG
        return true
        #else
        return false
        #endif
    }()

    /// Called on the main thread when the desktop restores a state snapshot.
    public static var onStateRestore: (([String: Any]) -> Void)?

    /// Called on the main thread when the desktop dispatches an action.
    public static var onDispatch: (([String: Any]) -> Void)?

    private static let lock = NSLock()
    private static var wantsNetworkCapture = false

    /// Connects to the desktop and starts the monitors the options turn on.
    /// Call it once, early, on the main thread (e.g. in
    /// `application(_:didFinishLaunchingWithOptions:)`).
    ///
    /// - Parameters:
    ///   - appName: Shown on the desktop; defaults to the bundle's display name.
    ///   - appVersion: Defaults to `CFBundleShortVersionString`.
    ///   - host: The desktop's address. Nil: this Mac on the Simulator, else
    ///     discovery (cached host, UDP beacon, Wi-Fi scan). An explicit host is never replaced.
    ///   - port: The desktop's port.
    ///   - pairingCode: The code from the desktop's Settings → Connection. With
    ///     it, a desktop that can't prove it knows the code is refused.
    ///   - enabled: False makes every DevConnect call a no-op.
    public static func start(
        appName: String? = nil,
        appVersion: String? = nil,
        host: String? = nil,
        port: Int = 9090,
        pairingCode: String? = nil,
        enabled: Bool = isDebugBuild,
        options: DevConnectOptions = DevConnectOptions()
    ) {
        guard enabled else { return }
        let info = Bundle.main.infoDictionary ?? [:]
        let code = pairingCode?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let explicitHost = host?.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        Core.start(
            appName: appName ?? info["CFBundleDisplayName"] as? String ?? info["CFBundleName"] as? String ?? "App",
            appVersion: appVersion ?? info["CFBundleShortVersionString"] as? String ?? "1.0",
            versionCode: info["CFBundleVersion"] as? String,
            host: explicitHost?.isEmpty == false && explicitHost != "auto" ? explicitHost : nil,
            port: port,
            pairingCode: code?.isEmpty == false ? code : nil,
            options: options
        )
        lock.lock()
        let capture = wantsNetworkCapture
        lock.unlock()
        if capture { NetworkCapture.enable() }
    }

    /// Disconnects and stops the monitors. Crash handlers stay installed.
    public static func stop() {
        Core.stop()
    }

    /// Started and enabled (connected or still trying).
    public static var isStarted: Bool {
        Core.shared != nil
    }

    // MARK: Network

    /// Captures `URLSession.shared` and every session created afterwards from
    /// `URLSessionConfiguration.default` or `.ephemeral`. Takes effect once
    /// `start` runs enabled; a no-op otherwise.
    public static func enableNetworkCapture() {
        lock.lock()
        wantsNetworkCapture = true
        lock.unlock()
        if isStarted { NetworkCapture.enable() }
    }

    /// Captures sessions made from [configuration] (for configurations not
    /// made from `.default` / `.ephemeral` after `enableNetworkCapture`).
    /// Call after `start`; a no-op when DevConnect isn't running.
    public static func installNetworkCapture(in configuration: URLSessionConfiguration) {
        guard isStarted else { return }
        NetworkCapture.install(in: configuration)
    }

    // MARK: Desktop controls

    /// Adds a command the desktop's Commands panel can run. [handler] runs on
    /// the main thread with the desktop's arguments; what it returns (or
    /// throws) goes back as the result.
    public static func registerCommand(_ name: String, handler: @escaping ([String: Any]?) throws -> Any?) {
        Registry.setCommand(name, handler)
        Core.shared?.announceCommands()
    }

    /// Lets the desktop's Storage page list and edit [adapter] as [storageType].
    public static func registerStorage(_ storageType: String, adapter: StorageAdapter) {
        Registry.setStorage(storageType, adapter)
    }

    /// Shows [defaults] on the desktop's Storage page (as `user_defaults`, or
    /// `user_defaults:<suiteName>`), editable there, and reports its writes and
    /// deletes as they happen. Pass the suite name of a suite's defaults.
    /// Call after `start`.
    public static func observeUserDefaults(_ defaults: UserDefaults = .standard, suiteName: String? = nil) {
        guard isStarted else { return }
        let store = UserDefaultsStore(defaults: defaults, suiteName: suiteName)
        store.observe()
        Registry.setStorage(store.storageType, store)
    }

    /// Reports Keychain operations as `secure_storage`; values always show as `***`.
    public static let keychainReporter = StorageReporter(storageType: "secure_storage")

    /// Lets the desktop's Database page browse and query the SQLite file at [path].
    public static func registerDatabase(name: String, path: String) {
        Registry.setDatabase(name, path: path)
    }
}
