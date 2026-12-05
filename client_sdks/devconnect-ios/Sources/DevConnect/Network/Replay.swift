import Foundation

/// A request as the app sent it: unredacted headers and the exact body bytes.
struct RawRequest {
    let method: String
    let url: URL
    let headers: [String: String]
    let body: Data?

    var urlRequest: URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.allHTTPHeaderFields = headers
        request.httpBody = body
        return request
    }
}

/// The last 100 raw requests, plus which of the last 1,000 had a body the
/// desktop only got a cut or placeholder of.
final class RequestCache {
    static let shared = RequestCache()

    private let lock = NSLock()
    private var raw: [String: RawRequest] = [:]
    private var rawOrder: [String] = []
    private var unreplayable: Set<String> = []
    private var unreplayableOrder: [String] = []

    func store(_ id: String, _ request: RawRequest, replayable: Bool) {
        lock.lock()
        defer { lock.unlock() }
        if raw.updateValue(request, forKey: id) == nil {
            rawOrder.append(id)
            if rawOrder.count > 100 { raw.removeValue(forKey: rawOrder.removeFirst()) }
        }
        if replayable {
            unreplayable.remove(id)
        } else if unreplayable.insert(id).inserted {
            unreplayableOrder.append(id)
            if unreplayableOrder.count > 1000 { unreplayable.remove(unreplayableOrder.removeFirst()) }
        }
    }

    func raw(_ id: String) -> RawRequest? {
        lock.lock()
        defer { lock.unlock() }
        return raw[id]
    }

    func isUnreplayable(_ id: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return unreplayable.contains(id)
    }
}

/// `server:network:replay {requestId, method, url, headers, body, edited}` (§8).
enum Replay {
    enum Plan: Equatable {
        case send(URLRequest)
        /// Not edited, not cached, and the desktop's copy of the body isn't the real one.
        case bodyUnavailable
        case invalid
    }

    static func plan(_ payload: [String: Any], cache: RequestCache = .shared) -> Plan {
        let id = payload["requestId"] as? String ?? ""
        let edited = payload["edited"] as? Bool ?? false
        if !edited {
            if let raw = cache.raw(id) { return .send(raw.urlRequest) }
            if cache.isUnreplayable(id) || isPlaceholder(payload["body"]) { return .bodyUnavailable }
        }
        guard let text = payload["url"] as? String, let url = URL(string: text), url.scheme != nil else { return .invalid }
        var request = URLRequest(url: url)
        request.httpMethod = (payload["method"] as? String ?? "GET").uppercased()
        for (name, value) in payload["headers"] as? [String: Any] ?? [:]
        where name.caseInsensitiveCompare("content-length") != .orderedSame {
            request.setValue("\(value)", forHTTPHeaderField: name)
        }
        switch payload["body"] {
        case nil, is NSNull:
            break
        case let text as String:
            request.httpBody = Data(text.utf8)
        case let other?:
            request.httpBody = encodeJSON(other).map { Data($0.utf8) }
        }
        return .send(request)
    }

    /// `<N bytes>`-style summaries and `data:` URLs stand in for bodies the desktop never had.
    static func isPlaceholder(_ body: Any?) -> Bool {
        guard let text = body as? String else { return false }
        return text.hasPrefix("data:") || (text.hasPrefix("<") && text.hasSuffix("bytes>"))
    }

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        NetworkCapture.install(in: configuration)
        return URLSession(configuration: configuration)
    }()

    /// Sends [request] through capture, its events marked `replayOf: id`.
    static func send(_ request: URLRequest, replayOf id: String) {
        guard let marked = (request as NSURLRequest).mutableCopy() as? NSMutableURLRequest else { return }
        URLProtocol.setProperty(id, forKey: CaptureProtocol.replayOfKey, in: marked)
        session.dataTask(with: marked as URLRequest).resume()
    }
}
