import Foundation

/// Breakpoint rules from `server:breakpoints:update` (trusted sessions only)
/// and the requests held at them until the desktop resumes them.
final class Breakpoints {
    enum Stage: String { case request, response }

    struct Rule {
        let id: String
        let method: String
        let url: NSRegularExpression?
        let stage: String

        init?(json: [String: Any]) {
            guard let id = json["id"] as? String, json["enabled"] as? Bool ?? true else { return nil }
            self.id = id
            method = (json["method"] as? String ?? "*").uppercased()
            url = try? NSRegularExpression(pattern: json["urlPattern"] as? String ?? ".*")
            stage = json["stage"] as? String ?? "both"
        }

        func matches(method: String, url: String, stage: Stage) -> Bool {
            guard self.stage == "both" || self.stage == stage.rawValue,
                  self.method == "*" || self.method == method.uppercased(),
                  let pattern = self.url else { return false }
            return MockRule.contains(pattern, url)
        }
    }

    static let shared = Breakpoints()

    private let lock = NSLock()
    private var rules: [Rule] = []
    private var held: [String: ([String: Any]?) -> Void] = [:]

    /// `{rules: [...]}` replaces the whole list.
    func update(_ payload: [String: Any]) {
        let parsed = (payload["rules"] as? [Any] ?? []).compactMap { ($0 as? [String: Any]).flatMap(Rule.init(json:)) }
        lock.lock()
        rules = parsed
        lock.unlock()
    }

    func rule(method: String, url: String, stage: Stage) -> Rule? {
        lock.lock()
        defer { lock.unlock() }
        return rules.first { $0.matches(method: method, url: url, stage: stage) }
    }

    /// Holds hit [hitId] until the desktop resumes it ([resume] gets its
    /// payload), [timeoutMs] pass or the session ends ([resume] gets nil: go on
    /// unmodified). [onTimeout] runs first on a timeout.
    func hold(_ hitId: String, timeoutMs: Int, onTimeout: @escaping () -> Void,
              resume: @escaping ([String: Any]?) -> Void) {
        lock.lock()
        held[hitId] = resume
        lock.unlock()
        DispatchQueue.global().asyncAfter(deadline: .now() + .milliseconds(timeoutMs)) { [weak self] in
            guard let waiting = self?.take(hitId) else { return }
            onTimeout()
            waiting(nil)
        }
    }

    /// False when [hitId] isn't held (any more).
    func resume(_ hitId: String, with payload: [String: Any]) -> Bool {
        guard let waiting = take(hitId) else { return false }
        waiting(payload)
        return true
    }

    /// The session is over: rules go, held requests continue unmodified.
    func reset() {
        lock.lock()
        rules = []
        let waiting = Array(held.values)
        held = [:]
        lock.unlock()
        waiting.forEach { $0(nil) }
    }

    private func take(_ hitId: String) -> (([String: Any]?) -> Void)? {
        lock.lock()
        defer { lock.unlock() }
        return held.removeValue(forKey: hitId)
    }
}
