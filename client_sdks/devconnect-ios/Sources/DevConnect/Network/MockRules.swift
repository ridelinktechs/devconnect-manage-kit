import Foundation

/// A mock rule from `server:mock_rules_update`, same semantics as the other
/// SDKs: method (exact), URL regex (unanchored), header regexes, device scope
/// and expiry decide the match; the response has status, headers, body and delay.
struct MockRule {
    let id: String
    let method: String
    let url: NSRegularExpression?
    let headers: [(name: String, pattern: NSRegularExpression?)]
    let status: Int
    let responseHeaders: [String: String]
    let body: String
    let delayMs: Int
    let deviceIds: [String]
    let expiresAt: Date?

    /// Nil for a rule that is malformed (no id) or disabled.
    init?(json: [String: Any]) {
        guard let id = json["id"] as? String, json["enabled"] as? Bool ?? true else { return nil }
        let match = json["match"] as? [String: Any] ?? [:]
        let response = json["response"] as? [String: Any] ?? [:]
        self.id = id
        method = (match["method"] as? String ?? "GET").uppercased()
        url = try? NSRegularExpression(pattern: match["url"] as? String ?? ".*")
        headers = (match["headers"] as? [String: Any] ?? [:]).map { name, pattern in
            (name, try? NSRegularExpression(pattern: "\(pattern)"))
        }
        status = (response["status"] as? NSNumber)?.intValue ?? 200
        responseHeaders = (response["headers"] as? [String: Any] ?? [:]).mapValues { "\($0)" }
        switch response["body"] {
        case nil, is NSNull: body = ""
        case let text as String: body = text
        case let other?: body = encodeJSON(other) ?? "\(other)"
        }
        delayMs = max(0, (response["delayMs"] as? NSNumber)?.intValue ?? 0)
        deviceIds = ((json["scope"] as? [String: Any])?["deviceIds"] as? [Any] ?? []).map { "\($0)" }
        expiresAt = (json["expiresAt"] as? String).flatMap(Self.parseISO)
    }

    func matches(method: String, url: String, headers: [String: String], deviceIds: Set<String>, now: Date) -> Bool {
        if let expiresAt, expiresAt <= now { return false }
        if !self.deviceIds.isEmpty, deviceIds.isDisjoint(with: self.deviceIds) { return false }
        guard self.method == method.uppercased(), let pattern = self.url, Self.contains(pattern, url) else { return false }
        return self.headers.allSatisfy { name, pattern in
            // A request without the header, or a bad pattern, never matches.
            guard let pattern,
                  let actual = headers.first(where: { $0.key.caseInsensitiveCompare(name) == .orderedSame })?.value
            else { return false }
            return Self.contains(pattern, actual)
        }
    }

    static func contains(_ pattern: NSRegularExpression, _ text: String) -> Bool {
        pattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    /// ISO-8601 as the desktop writes it: a `T`, optional seconds and fraction,
    /// then `Z`, `±hh:mm` or nothing (device-local time). Nil if invalid.
    static func parseISO(_ text: String) -> Date? {
        let pattern = #"^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2})(?::(\d{2})(\.\d{1,9})?)?(Z|[+-]\d{2}:\d{2})?$"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        func group(_ i: Int) -> String? {
            Range(match.range(at: i), in: text).map { String(text[$0]) }
        }
        let numbers = (1...6).map { group($0).flatMap { Int($0) } ?? 0 }
        var zone = TimeZone.current
        if let offset = group(8) {
            if offset == "Z" {
                zone = TimeZone(secondsFromGMT: 0)!
            } else {
                let sign = offset.hasPrefix("-") ? -1 : 1
                let parts = offset.dropFirst().split(separator: ":").compactMap { Int($0) }
                guard parts.count == 2, parts[0] < 24, parts[1] < 60,
                      let fixed = TimeZone(secondsFromGMT: sign * (parts[0] * 3600 + parts[1] * 60)) else { return nil }
                zone = fixed
            }
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let components = DateComponents(
            year: numbers[0], month: numbers[1], day: numbers[2],
            hour: numbers[3], minute: numbers[4], second: numbers[5]
        )
        guard let date = calendar.date(from: components) else { return nil }
        // Reject dates the calendar rolled over (month 13, Feb 30, hour 25).
        let back = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        guard [back.year, back.month, back.day, back.hour, back.minute, back.second] == numbers.map(Optional.some) else {
            return nil
        }
        return date.addingTimeInterval(group(7).flatMap { Double("0" + $0) } ?? 0)
    }
}

/// The rules the desktop pushed; replaced whole on every update, dropped on disconnect.
final class MockRules {
    static let shared = MockRules()

    private let lock = NSLock()
    private var rules: [MockRule] = []

    /// `{rules: [...]}`: the full list; malformed rules are skipped.
    func update(_ payload: [String: Any]) {
        let parsed = (payload["rules"] as? [Any] ?? []).compactMap { ($0 as? [String: Any]).flatMap(MockRule.init(json:)) }
        lock.lock()
        rules = parsed
        lock.unlock()
    }

    func clear() {
        update([:])
    }

    func match(method: String, url: String, headers: [String: String], deviceIds: Set<String>, now: Date = Date()) -> MockRule? {
        lock.lock()
        defer { lock.unlock() }
        return rules.first { $0.matches(method: method, url: url, headers: headers, deviceIds: deviceIds, now: now) }
    }
}
