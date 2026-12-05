import Foundation
import Network

/// Finds the desktop when no host was given. Simulator (and Mac): this machine.
/// Device: the cached host if it still answers with the same machineId, else a
/// UDP beacon (preferring the cached machineId), else a scan of the Wi-Fi /24
/// accepting only hosts that answer as DevConnect.
final class Discovery {
    static let beaconPort: UInt16 = 41234
    static let desktopAppName = "DevConnect Manage Tool"

    /// Calls [completion] on a background queue with a host, or nil.
    func find(port: Int, rejected: Set<String>, completion: @escaping (String?) -> Void) {
        #if targetEnvironment(simulator) || os(macOS) || targetEnvironment(macCatalyst)
        completion("127.0.0.1")
        #else
        DispatchQueue.global(qos: .utility).async {
            completion(Self.search(port: port, rejected: rejected))
        }
        #endif
    }

    private static func search(port: Int, rejected: Set<String>) -> String? {
        let cached = readCache(port: port)
        if let cached {
            if let id = identify(host: cached.host, port: port, timeout: 1.5), id == cached.machineId,
               !rejected.contains("\(cached.host)|\(id)") {
                return cached.host
            }
            clearCache()
        }
        if let host = listenForBeacon(port: port, preferring: cached?.machineId, rejected: rejected) {
            return host
        }
        return scanSubnet(port: port, rejected: rejected)
    }

    // MARK: Cache

    static func saveCache(host: String, port: Int, machineId: String) {
        Identity.defaults.set(
            ["host": host, "port": port, "machineId": machineId, "savedAt": Date().timeIntervalSince1970],
            forKey: "hostCache"
        )
    }

    private static func readCache(port: Int) -> (host: String, machineId: String)? {
        guard let cache = Identity.defaults.dictionary(forKey: "hostCache"),
              let host = cache["host"] as? String, let machineId = cache["machineId"] as? String,
              cache["port"] as? Int == port,
              let savedAt = cache["savedAt"] as? TimeInterval,
              Date().timeIntervalSince1970 - savedAt < 24 * 3600 else { return nil }
        return (host, machineId)
    }

    private static func clearCache() {
        Identity.defaults.removeObject(forKey: "hostCache")
    }

    // MARK: Probes

    /// The machineId of the DevConnect desktop answering `GET http://host:port/`,
    /// or nil when nothing (or something else) answers. Blocks.
    static func identify(host: String, port: Int, timeout: TimeInterval, session: URLSession? = nil) -> String? {
        guard let url = URL(string: "http://\(host):\(port)/") else { return nil }
        let probe = session ?? URLSession(configuration: NetworkCapture.internalConfiguration())
        defer { if session == nil { probe.invalidateAndCancel() } }
        let done = DispatchSemaphore(value: 0)
        var machineId: String?
        probe.dataTask(with: URLRequest(url: url, timeoutInterval: timeout)) { data, _, _ in
            if let data, let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
               json["app"] as? String == desktopAppName {
                machineId = json["machineId"] as? String ?? ""
            }
            done.signal()
        }.resume()
        done.wait()
        return machineId
    }

    /// Listens for the desktop's beacon (sent every 2 s) for up to [window]
    /// seconds; a beacon from [machineId] wins at once, else the first one.
    /// Receiving broadcasts on a device needs the multicast entitlement.
    private static func listenForBeacon(
        port: Int, preferring machineId: String?, rejected: Set<String>, window: TimeInterval = 2.5
    ) -> String? {
        let parameters = NWParameters.udp
        parameters.allowLocalEndpointReuse = true
        guard let beaconPort = NWEndpoint.Port(rawValue: beaconPort),
              let listener = try? NWListener(using: parameters, on: beaconPort) else { return nil }
        let queue = DispatchQueue(label: "com.devconnect.beacon")
        let done = DispatchSemaphore(value: 0)
        var first: String?
        var preferred: String?
        var connections: [NWConnection] = []

        func handle(_ data: Data, from host: String) {
            guard let beacon = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  beacon["type"] as? String == "devconnect_beacon",
                  (beacon["port"] as? NSNumber)?.intValue == port else { return }
            let id = beacon["machineId"] as? String ?? ""
            guard !rejected.contains("\(host)|\(id)"), preferred == nil else { return }
            if machineId == nil || id == machineId {
                preferred = host
                done.signal()
            } else if first == nil {
                first = host
            }
        }

        listener.newConnectionHandler = { connection in
            connections.append(connection)
            connection.start(queue: queue)
            func next() {
                connection.receiveMessage { data, _, _, error in
                    if let data, case .hostPort(let host, _) = connection.endpoint, let address = Self.address(host) {
                        handle(data, from: address)
                    }
                    if error == nil { next() }
                }
            }
            next()
        }
        listener.start(queue: queue)
        _ = done.wait(timeout: .now() + window)
        return queue.sync {
            listener.cancel()
            connections.forEach { $0.cancel() }
            return preferred ?? first
        }
    }

    private static func address(_ host: NWEndpoint.Host) -> String? {
        switch host {
        case .ipv4(let address):
            return address.rawValue.map(String.init).joined(separator: ".")
        case .name(let name, _):
            return name
        default:
            return nil
        }
    }

    /// Probes .1–.254 of this device's Wi-Fi/Ethernet /24, 32 at a time, each
    /// with a 300 ms timeout; the first host answering as DevConnect wins.
    private static func scanSubnet(port: Int, rejected: Set<String>) -> String? {
        guard let own = localIPv4() else { return nil }
        let prefix = own.split(separator: ".").prefix(3).joined(separator: ".")
        let session = URLSession(configuration: NetworkCapture.internalConfiguration())
        defer { session.invalidateAndCancel() }
        let slots = DispatchSemaphore(value: 32)
        let group = DispatchGroup()
        let lock = NSLock()
        var found: String?
        for last in 1...254 {
            let host = "\(prefix).\(last)"
            guard host != own else { continue }
            slots.wait()
            lock.lock()
            let done = found != nil
            lock.unlock()
            if done {
                slots.signal()
                break
            }
            group.enter()
            DispatchQueue.global(qos: .utility).async {
                defer {
                    slots.signal()
                    group.leave()
                }
                guard let id = identify(host: host, port: port, timeout: 0.3, session: session),
                      !rejected.contains("\(host)|\(id)") else { return }
                lock.lock()
                if found == nil { found = host }
                lock.unlock()
            }
        }
        group.wait()
        return found
    }

    /// This device's IPv4 address on Wi-Fi (en0) or another `en` interface.
    static func localIPv4() -> String? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return nil }
        defer { freeifaddrs(list) }
        var candidates: [(name: String, address: String)] = []
        for pointer in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let entry = pointer.pointee
            let flags = Int32(entry.ifa_flags)
            guard let socketAddress = entry.ifa_addr, socketAddress.pointee.sa_family == UInt8(AF_INET),
                  flags & IFF_UP != 0, flags & IFF_RUNNING != 0, flags & IFF_LOOPBACK == 0 else { continue }
            let name = String(cString: entry.ifa_name)
            guard name.hasPrefix("en") else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(socketAddress, socklen_t(socketAddress.pointee.sa_len), &host, socklen_t(host.count),
                              nil, 0, NI_NUMERICHOST) == 0 else { continue }
            candidates.append((name, String(cString: host)))
        }
        return (candidates.first { $0.name == "en0" } ?? candidates.first)?.address
    }
}
