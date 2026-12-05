@testable import DevConnect
import XCTest

final class MockRuleTests: XCTestCase {
    /// A rule in the shape the desktop's `MockRule.toWireJson` sends.
    private func wire(
        id: String = "r1", method: String = "GET", url: String = "/users/\\d+", enabled: Bool = true,
        headers: [String: String]? = nil, deviceIds: [String]? = nil, expiresAt: String? = nil,
        body: Any = "{\"ok\":true}"
    ) -> [String: Any] {
        var match: [String: Any] = ["method": method, "url": url]
        if let headers { match["headers"] = headers }
        var rule: [String: Any] = [
            "id": id, "name": "Rule", "enabled": enabled, "match": match,
            "response": ["status": 201, "body": body, "headers": ["X-Mock": "1"], "delayMs": 50],
        ]
        if let deviceIds { rule["scope"] = ["deviceIds": deviceIds] }
        if let expiresAt { rule["expiresAt"] = expiresAt }
        return rule
    }

    private func matches(_ rule: [String: Any], method: String = "GET", url: String = "https://api.test/users/42",
                         headers: [String: String] = [:], deviceIds: Set<String> = ["dev-1"]) -> Bool {
        let store = MockRules()
        store.update(["rules": [rule]])
        return store.match(method: method, url: url, headers: headers, deviceIds: deviceIds) != nil
    }

    func testParsesTheDesktopWireShape() {
        let rule = MockRule(json: wire())
        XCTAssertEqual(rule?.id, "r1")
        XCTAssertEqual(rule?.status, 201)
        XCTAssertEqual(rule?.body, "{\"ok\":true}")
        XCTAssertEqual(rule?.responseHeaders, ["X-Mock": "1"])
        XCTAssertEqual(rule?.delayMs, 50)
        XCTAssertEqual(MockRule(json: wire(body: ["a": 1]))?.body, "{\"a\":1}")
    }

    func testMethodIsExactAndUrlRegexUnanchored() {
        XCTAssertTrue(matches(wire()))
        XCTAssertTrue(matches(wire(), method: "get"))
        XCTAssertFalse(matches(wire(), method: "POST"))
        XCTAssertFalse(matches(wire(), url: "https://api.test/users/me"))
        XCTAssertFalse(matches(wire(url: "([")), "an invalid regex never matches")
    }

    func testHeaderPatternsNeedTheHeader() {
        let rule = wire(headers: ["x-trace": "^abc"])
        XCTAssertTrue(matches(rule, headers: ["X-Trace": "abc-1"]))
        XCTAssertFalse(matches(rule, headers: ["X-Trace": "zzz"]))
        XCTAssertFalse(matches(rule))
    }

    func testScopeExpiryAndDisabledRules() {
        XCTAssertTrue(matches(wire(deviceIds: ["dev-1"])))
        XCTAssertTrue(matches(wire(deviceIds: ["dev-1-2"]), deviceIds: ["dev-1", "dev-1-2"]))
        XCTAssertFalse(matches(wire(deviceIds: ["other"])))
        XCTAssertFalse(matches(wire(expiresAt: "2001-01-01T00:00Z")))
        XCTAssertTrue(matches(wire(expiresAt: "2999-01-01T00:00:00Z")))
        XCTAssertFalse(matches(wire(enabled: false)))
    }

    func testUpdatesReplaceTheListAndSkipMalformedRules() {
        let store = MockRules()
        store.update(["rules": [wire(id: "a"), ["match": [:]], "junk"]])
        XCTAssertEqual(store.match(method: "GET", url: "/users/1", headers: [:], deviceIds: [])?.id, "a")
        store.update(["rules": []])
        XCTAssertNil(store.match(method: "GET", url: "/users/1", headers: [:], deviceIds: []))
    }

    func testIsoTimes() {
        XCTAssertEqual(MockRule.parseISO("2026-01-02T03:04Z")?.timeIntervalSince1970, 1_767_323_040)
        XCTAssertEqual(MockRule.parseISO("2026-01-02T05:04:05.5+02:00")?.timeIntervalSince1970, 1_767_323_045.5)
        let local = MockRule.parseISO("2026-01-02T03:04")
        XCTAssertEqual(local.map { Calendar.current.component(.hour, from: $0) }, 3)
        XCTAssertNil(MockRule.parseISO("2026-13-01T00:00Z"))
        XCTAssertNil(MockRule.parseISO("2026-02-30T00:00Z"))
        XCTAssertNil(MockRule.parseISO("tomorrow"))
    }

    func testBreakpointRules() {
        let rule = Breakpoints.Rule(json: ["id": "b", "enabled": true, "method": "*", "urlPattern": "/pay", "stage": "response"])
        XCTAssertEqual(rule?.matches(method: "POST", url: "https://x/pay", stage: .response), true)
        XCTAssertEqual(rule?.matches(method: "POST", url: "https://x/pay", stage: .request), false)
        let both = Breakpoints.Rule(json: ["id": "c", "method": "put", "urlPattern": "x", "stage": "both"])
        XCTAssertEqual(both?.matches(method: "PUT", url: "x", stage: .request), true)
        XCTAssertEqual(both?.matches(method: "GET", url: "x", stage: .request), false)
        XCTAssertNil(Breakpoints.Rule(json: ["id": "d", "enabled": false]))
    }

    func testHeldBreakpointsResumeOrGoOnUnmodified() {
        let breakpoints = Breakpoints()
        var results: [String] = []
        breakpoints.hold("h1", timeoutMs: 60_000, onTimeout: {}) { results.append($0?["action"] as? String ?? "none") }
        breakpoints.hold("h2", timeoutMs: 60_000, onTimeout: {}) { results.append($0?["action"] as? String ?? "none") }
        XCTAssertTrue(breakpoints.resume("h1", with: ["action": "abort"]))
        XCTAssertFalse(breakpoints.resume("h1", with: ["action": "continue"]))
        breakpoints.reset()
        XCTAssertEqual(results, ["abort", "none"])

        let timedOut = expectation(description: "timeout")
        breakpoints.hold("h3", timeoutMs: 10, onTimeout: { timedOut.fulfill() }) { XCTAssertNil($0) }
        wait(for: [timedOut], timeout: 2)
    }
}
