import CryptoKit
import Foundation
#if canImport(UIKit)
import UIKit
#endif

/// This device as the handshake describes it.
struct Identity {
    static let sdkVersion = "1.0.0"

    /// SDK-private defaults: the fallback device id and the host cache.
    static let defaults = UserDefaults(suiteName: "com.devconnect.sdk") ?? .standard

    let deviceId: String
    let deviceName: String
    let osVersion: String
    let model: String

    /// One line for error reports, e.g. `iOS 17.4 | iPhone15,2`.
    var summary: String { "\(osVersion) | \(model)" }

    /// Reads the device; UIDevice wants the main thread.
    static func current() -> Identity {
        let model = hardwareModel()
        #if canImport(UIKit)
        let device = UIDevice.current
        // iOS 16+ reports just "iPhone" without the device-name entitlement.
        let name = device.name == device.model ? "\(device.name) (\(model))" : device.name
        return Identity(
            deviceId: stableId(vendor: device.identifierForVendor?.uuidString),
            deviceName: name,
            osVersion: "\(device.systemName) \(device.systemVersion)",
            model: model
        )
        #else
        let os = ProcessInfo.processInfo.operatingSystemVersion
        // Only tests run on macOS: no device id to keep.
        return Identity(
            deviceId: stableId(vendor: "mac"),
            deviceName: "Mac",
            osVersion: "macOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion)",
            model: model
        )
        #endif
    }

    func deviceInfo(appName: String, appVersion: String, versionCode: String?) -> [String: Any] {
        var info: [String: Any] = [
            "deviceId": deviceId,
            "deviceName": deviceName,
            "platform": "ios",
            "osVersion": osVersion,
            "appName": appName,
            "appVersion": appVersion,
            "sdkVersion": Self.sdkVersion,
        ]
        if let versionCode { info["versionCode"] = versionCode }
        return info
    }

    /// The same id on every launch: the vendor id (shared by a vendor's apps)
    /// and the bundle id, hashed into UUID form.
    static func stableId(vendor: String?) -> String {
        let vendorId = vendor ?? fallbackVendorId()
        let seed = "\(vendorId):\(Bundle.main.bundleIdentifier ?? "app")"
        let hex = Crypto.hex(Data(SHA256.hash(data: Data(seed.utf8)))).prefix(32)
        let parts = [0..<8, 8..<12, 12..<16, 16..<20, 20..<32].map { range in
            String(hex.dropFirst(range.lowerBound).prefix(range.count))
        }
        return parts.joined(separator: "-")
    }

    /// identifierForVendor can be nil right after a reboot; keep our own then.
    private static func fallbackVendorId() -> String {
        if let saved = defaults.string(forKey: "vendorId") { return saved }
        let fresh = UUID().uuidString
        defaults.set(fresh, forKey: "vendorId")
        return fresh
    }

    private static func hardwareModel() -> String {
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] {
            return simulated
        }
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { bytes in
            String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
        }
    }
}
