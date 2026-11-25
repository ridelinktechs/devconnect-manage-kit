import Foundation

/// A key-value store the desktop's Storage page can list, edit, delete from and clear.
public protocol StorageAdapter {
    func all() throws -> [String: Any]
    func set(_ key: String, value: Any?) throws
    func remove(_ key: String) throws
    func clear() throws
}

/// Reports one store's operations as `client:storage:operation`, for stores
/// DevConnect can't observe itself.
public struct StorageReporter {
    public let storageType: String

    public init(storageType: String) {
        self.storageType = storageType
    }

    public func reportRead(_ key: String, value: Any? = nil) {
        DevConnect.reportStorageOperation(storageType: storageType, key: key, value: value, operation: "read")
    }

    public func reportWrite(_ key: String, value: Any? = nil) {
        DevConnect.reportStorageOperation(storageType: storageType, key: key, value: value, operation: "write")
    }

    public func reportDelete(_ key: String) {
        DevConnect.reportStorageOperation(storageType: storageType, key: key, operation: "delete")
    }

    public func reportClear() {
        DevConnect.reportStorageOperation(storageType: storageType, key: "*", operation: "clear")
    }
}

/// A UserDefaults domain for the Storage page; its writes and deletes are
/// reported by diffing the domain whenever UserDefaults says something changed.
final class UserDefaultsStore: StorageAdapter {
    let storageType: String
    private let defaults: UserDefaults
    private let domain: String
    private let lock = NSLock()
    private var snapshot: [String: Any] = [:]
    private var observer: NSObjectProtocol?

    init(defaults: UserDefaults, suiteName: String?) {
        self.defaults = defaults
        domain = suiteName ?? Bundle.main.bundleIdentifier ?? ""
        storageType = suiteName.map { "user_defaults:\($0)" } ?? "user_defaults"
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    func all() -> [String: Any] {
        defaults.persistentDomain(forName: domain) ?? [:]
    }

    func set(_ key: String, value: Any?) {
        if let value = Self.propertyList(value) {
            defaults.set(value, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }

    func remove(_ key: String) {
        defaults.removeObject(forKey: key)
    }

    func clear() {
        all().keys.forEach(defaults.removeObject)
    }

    func observe() {
        snapshot = all()
        // Any instance may change this domain, so every change notification counts.
        observer = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: nil
        ) { [weak self] _ in self?.reportChanges() }
    }

    private func reportChanges() {
        let now = all()
        lock.lock()
        let before = snapshot
        snapshot = now
        lock.unlock()
        for (key, value) in now where !((before[key] as AnyObject?)?.isEqual(value) ?? false) {
            DevConnect.reportStorageOperation(storageType: storageType, key: key, value: value, operation: "write")
        }
        for key in before.keys where now[key] == nil {
            DevConnect.reportStorageOperation(storageType: storageType, key: key, operation: "delete")
        }
    }

    /// A JSON value from the desktop as a property list (nulls dropped), nil for null.
    static func propertyList(_ value: Any?) -> Any? {
        switch value {
        case nil, is NSNull:
            return nil
        case let list as [Any]:
            return list.compactMap(propertyList)
        case let map as [String: Any]:
            return map.compactMapValues(propertyList)
        default:
            return value
        }
    }
}
