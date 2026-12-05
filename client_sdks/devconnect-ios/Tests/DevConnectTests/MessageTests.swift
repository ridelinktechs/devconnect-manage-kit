@testable import DevConnect
import XCTest

final class MessageTests: XCTestCase {
    private struct Point: Encodable {
        let x: Int
    }

    private struct Failure: Error {}

    func testEnvelopeCarriesEveryField() throws {
        let text = try XCTUnwrap(envelope(type: "client:log", deviceId: "dev-1", payload: ["message": "hi"], correlationId: "c-1"))
        let message = try XCTUnwrap(decodeJSON(text))
        XCTAssertFalse((message["id"] as? String ?? "").isEmpty)
        XCTAssertEqual(message["type"] as? String, "client:log")
        XCTAssertEqual(message["deviceId"] as? String, "dev-1")
        XCTAssertGreaterThan((message["timestamp"] as? NSNumber)?.int64Value ?? 0, 1_700_000_000_000)
        XCTAssertEqual(message["payload"] as? [String: String], ["message": "hi"])
        XCTAssertEqual(message["correlationId"] as? String, "c-1")
        let plain = try XCTUnwrap(decodeJSON(envelope(type: "t", deviceId: "d", payload: [:]) ?? ""))
        XCTAssertNil(plain["correlationId"])
    }

    func testAnyValueBecomesJson() throws {
        let missing: String? = nil
        let payload: [String: Any] = [
            "date": Date(timeIntervalSince1970: 0),
            "data": Data([1, 2, 3]),
            "nan": Double.nan,
            "nil": missing as Any,
            "flag": true,
            "count": 3,
            "nested": ["url": URL(string: "https://x.test")!, "list": [1, "a", Double.infinity]],
            "error": Failure(),
            "point": Point(x: 2),
        ]
        let text = try XCTUnwrap(envelope(type: "t", deviceId: "d", payload: payload))
        let json = try XCTUnwrap(decodeJSON(text)?["payload"] as? [String: Any])
        XCTAssertEqual(json["date"] as? String, "1970-01-01T00:00:00Z")
        XCTAssertEqual(json["data"] as? String, "<3 bytes>")
        XCTAssertTrue(json["nan"] is NSNull)
        XCTAssertTrue(json["nil"] is NSNull)
        XCTAssertEqual(json["flag"] as? Bool, true)
        XCTAssertEqual(json["count"] as? Int, 3)
        let nested = try XCTUnwrap(json["nested"] as? [String: Any])
        XCTAssertEqual(nested["url"] as? String, "https://x.test")
        XCTAssertEqual((nested["list"] as? [Any])?.count, 3)
        XCTAssertEqual((json["error"] as? [String: Any])?["name"] as? String, "Failure")
        XCTAssertEqual(json["point"] as? [String: Int], ["x": 2])
        XCTAssertTrue(text.contains("\"flag\":true"))
    }

    func testOtherMessagesAreLeftUnmasked() {
        let text = envelope(type: "client:log", deviceId: "d", payload: ["requestHeaders": ["Authorization": "x"]])!
        XCTAssertEqual(Client.masked(type: "client:log", text: text), text)
    }

    func testBreakpointHitHeadersAreMaskedForUntrustedSessions() throws {
        let text = envelope(type: "client:breakpoint:hit", deviceId: "d", payload: [
            "request": ["headers": ["Cookie": "a"], "method": "GET"],
            "response": ["headers": ["Set-Cookie": "b"], "status": 200],
        ])!
        let payload = try XCTUnwrap(decodeJSON(Client.masked(type: "client:breakpoint:hit", text: text))?["payload"] as? [String: Any])
        XCTAssertEqual((payload["request"] as? [String: Any])?["headers"] as? [String: String], ["Cookie": "[REDACTED]"])
        XCTAssertEqual((payload["response"] as? [String: Any])?["headers"] as? [String: String], ["Set-Cookie": "[REDACTED]"])
        XCTAssertEqual((payload["request"] as? [String: Any])?["method"] as? String, "GET")
    }
}
