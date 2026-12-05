@testable import DevConnect
import XCTest

final class NetworkBodyTests: XCTestCase {
    func testNoBody() {
        let body = CapturedBody(nil, contentType: nil, maxTextBytes: 10)
        XCTAssertNil(body.value)
        XCTAssertTrue(body.replayable)
        XCTAssertFalse(body.truncated)
    }

    func testTextUnderTheCapIsExact() {
        let body = CapturedBody(Data("{\"a\":1}".utf8), contentType: "application/json; charset=utf-8", maxTextBytes: 100)
        XCTAssertEqual(body.value, "{\"a\":1}")
        XCTAssertTrue(body.replayable)
        XCTAssertFalse(body.truncated)
    }

    func testTextOverTheCapIsCutOnACharacter() {
        let body = CapturedBody(Data("aaé".utf8), contentType: "text/plain", maxTextBytes: 3)
        XCTAssertEqual(body.value, "aa")
        XCTAssertTrue(body.truncated)
        XCTAssertFalse(body.replayable)
    }

    func testUntypedUtf8IsText() {
        XCTAssertEqual(CapturedBody(Data("hello".utf8), contentType: nil, maxTextBytes: 100).value, "hello")
    }

    func testSmallBinaryIsADataUrlAndBigBinaryItsSize() {
        let png = CapturedBody(Data([0x89, 0x50, 0x4E, 0x47]), contentType: "image/png", maxTextBytes: 100)
        XCTAssertEqual(png.value, "data:image/png;base64,iVBORw==")
        XCTAssertFalse(png.replayable)
        let big = CapturedBody(prefix: Data([0xFF]), totalBytes: 2_000_000, contentType: "application/octet-stream", maxTextBytes: 100)
        XCTAssertEqual(big.value, "<2000000 bytes>")
        XCTAssertFalse(big.replayable)
    }

    func testReplayUsesTheCachedRawRequestUnlessEdited() throws {
        let cache = RequestCache()
        let url = try XCTUnwrap(URL(string: "https://api.test/login"))
        cache.store("r1", RawRequest(method: "POST", url: url, headers: ["Authorization": "Bearer secret"],
                                     body: Data([0, 1, 2])), replayable: false)
        let payload: [String: Any] = [
            "requestId": "r1", "method": "PUT", "url": "https://api.test/edited",
            "headers": ["Authorization": "[REDACTED]", "Content-Length": "9"], "body": "{\"x\":1}",
        ]
        guard case .send(let raw) = Replay.plan(payload.merging(["edited": false]) { $1 }, cache: cache) else {
            return XCTFail("expected the raw request")
        }
        XCTAssertEqual(raw.httpMethod, "POST")
        XCTAssertEqual(raw.value(forHTTPHeaderField: "Authorization"), "Bearer secret")
        XCTAssertEqual(raw.httpBody, Data([0, 1, 2]))

        guard case .send(let edited) = Replay.plan(payload.merging(["edited": true]) { $1 }, cache: cache) else {
            return XCTFail("expected the edited request")
        }
        XCTAssertEqual(edited.httpMethod, "PUT")
        XCTAssertEqual(edited.url?.absoluteString, "https://api.test/edited")
        XCTAssertNil(edited.value(forHTTPHeaderField: "Content-Length"))
        XCTAssertEqual(edited.httpBody, Data("{\"x\":1}".utf8))
    }

    func testReplayWithoutTheRawRequestNeedsAReplayableBody() {
        let cache = RequestCache()
        cache.store("cut", RawRequest(method: "GET", url: URL(string: "https://a.test")!, headers: [:], body: nil), replayable: false)
        for _ in 0..<100 {
            cache.store(UUID().uuidString, RawRequest(method: "GET", url: URL(string: "https://a.test")!, headers: [:], body: nil),
                        replayable: true)
        }
        XCTAssertNil(cache.raw("cut"), "evicted from the 100 raw requests")
        let base: [String: Any] = ["method": "POST", "url": "https://a.test/x", "edited": false]
        XCTAssertEqual(Replay.plan(base.merging(["requestId": "cut", "body": "text"]) { $1 }, cache: cache), .bodyUnavailable)
        XCTAssertEqual(Replay.plan(base.merging(["requestId": "old", "body": "<2048 bytes>"]) { $1 }, cache: cache), .bodyUnavailable)
        guard case .send(let request) = Replay.plan(base.merging(["requestId": "old", "body": "{}"]) { $1 }, cache: cache) else {
            return XCTFail("a plain body can be sent again from the desktop's copy")
        }
        XCTAssertEqual(request.httpBody, Data("{}".utf8))
        XCTAssertEqual(Replay.plan(["requestId": "x", "url": "not a url", "edited": true], cache: cache), .invalid)
    }
}
