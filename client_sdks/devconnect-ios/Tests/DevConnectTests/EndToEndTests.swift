@testable import DevConnect
import XCTest

/// The SDK through its public API against [FakeDesktop]: the real
/// URLSessionWebSocketTask transport and the URLProtocol capture.
final class EndToEndTests: XCTestCase {
    private let quiet = DevConnectOptions(performanceMonitor: false, crashReporting: false)

    override func tearDown() {
        DevConnect.stop()
        super.tearDown()
    }

    /// The first message [desktop] got that [matches], waiting up to [timeout] seconds.
    @discardableResult
    private func waitFor(_ desktop: FakeDesktop, timeout: TimeInterval = 5, file: StaticString = #filePath,
                         line: UInt = #line, _ matches: @escaping ([String: Any]) -> Bool) -> [String: Any] {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let message = desktop.messages.first(where: matches) { return message }
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        XCTFail("the desktop never got the message", file: file, line: line)
        return [:]
    }

    private func type(_ type: String, _ check: @escaping ([String: Any], String?) -> Bool = { _, _ in true })
        -> ([String: Any]) -> Bool {
        { message in
            message["type"] as? String == type
                && check(message["payload"] as? [String: Any] ?? [:], message["correlationId"] as? String)
        }
    }

    func testHandshakeCommandsChunksAndCapturedTraffic() throws {
        let desktop = try FakeDesktop(pairingCode: "K7QM-2PXA")
        let echo = try EchoServer()
        DevConnect.registerCommand("echo") { args in args?["v"] }
        DevConnect.start(appName: "E2E", appVersion: "1.0", host: "127.0.0.1", port: desktop.port,
                         pairingCode: " k7qm-2pxa ", enabled: true, options: quiet)
        DevConnect.log("queued before the handshake")

        let handshake = waitFor(desktop, type("client:handshake"))
        let hello = handshake["payload"] as? [String: Any] ?? [:]
        XCTAssertEqual(hello["trust"] as? String, "loopback")
        XCTAssertEqual((hello["deviceInfo"] as? [String: Any])?["platform"] as? String, "ios")
        XCTAssertEqual((hello["deviceInfo"] as? [String: Any])?["appName"] as? String, "E2E")
        waitFor(desktop, type("client:log") { payload, _ in payload["message"] as? String == "queued before the handshake" })
        XCTAssertEqual(desktop.messages.first?["type"] as? String, "client:handshake")
        waitFor(desktop, type("client:custom:commands") { payload, _ in (payload["commands"] as? [String])?.contains("echo") == true })

        desktop.send(["id": "c1", "type": "server:custom:command", "correlationId": "c1",
                      "payload": ["command": "echo", "args": ["v": 7]]])
        let result = waitFor(desktop, type("client:custom:command_result") { _, id in id == "c1" })
        XCTAssertEqual((result["payload"] as? [String: Any])?["result"] as? Int, 7)
        desktop.send(["id": "c2", "type": "server:reload", "correlationId": "c2", "payload": [:]])
        let rejected = waitFor(desktop, type("client:command_rejected") { _, id in id == "c2" })
        XCTAssertEqual((rejected["payload"] as? [String: Any])?["reason"] as? String, "unsupported")
        desktop.send(["type": "server:ping", "payload": ["t": 42]])
        waitFor(desktop, type("client:pong") { payload, _ in payload["t"] as? Int == 42 })

        DevConnect.log(String(repeating: "x", count: 400_000))
        waitFor(desktop, type("client:log") { payload, _ in (payload["message"] as? String)?.count == 400_000 })
        XCTAssertGreaterThan(desktop.chunksReceived, 1)

        // A mocked request never reaches the network.
        DevConnect.enableNetworkCapture()
        for configuration in [URLSessionConfiguration.default, .ephemeral] {
            XCTAssertTrue(configuration.protocolClasses?.first is CaptureProtocol.Type)
            XCTAssertEqual(configuration.protocolClasses?.filter { $0 is CaptureProtocol.Type }.count, 1)
        }
        XCTAssertFalse(NetworkCapture.internalConfiguration().protocolClasses?.contains { $0 is CaptureProtocol.Type } ?? false)
        desktop.send(["id": "c3", "type": "server:mock_rules_update", "correlationId": "c3", "payload": ["rules": [[
            "id": "m1", "enabled": true, "match": ["method": "GET", "url": "devconnect\\.invalid/users/\\d+"],
            "response": ["status": 201, "body": "{\"mocked\":true}"],
        ]]]])
        waitFor(desktop, type("client:command_ack") { _, id in id == "c3" })
        let mocked = try fetch(URLRequest(url: URL(string: "https://api.devconnect.invalid/users/7")!))
        XCTAssertEqual(mocked.status, 201)
        XCTAssertEqual(mocked.body, "{\"mocked\":true}")
        waitFor(desktop, type("client:mocked_request") { payload, _ in payload["ruleId"] as? String == "m1" })
        waitFor(desktop, type("client:network:request_complete") { payload, _ in
            payload["statusCode"] as? Int == 201 && payload["responseBody"] as? String == "{\"mocked\":true}"
        })

        // A real request, held at a breakpoint and edited by the desktop.
        var post = URLRequest(url: URL(string: "http://127.0.0.1:\(echo.port)/echo")!)
        post.httpMethod = "POST"
        post.httpBody = Data("{\"n\":1}".utf8)
        post.setValue("application/json", forHTTPHeaderField: "Content-Type")
        post.setValue("Bearer secret", forHTTPHeaderField: "Authorization")
        let plain = try fetch(post)
        XCTAssertEqual(decodeJSON(plain.body)?["body"] as? String, "{\"n\":1}")
        let start = waitFor(desktop, type("client:network:request_start") { payload, _ in
            (payload["url"] as? String)?.hasSuffix("/echo") == true
        })
        let started = start["payload"] as? [String: Any] ?? [:]
        XCTAssertEqual(started["requestBody"] as? String, "{\"n\":1}")
        XCTAssertEqual(started["bodyReplayable"] as? Bool, true)
        XCTAssertEqual((started["requestHeaders"] as? [String: String])?["Authorization"], "Bearer secret", "loopback is trusted")

        desktop.send(["id": "c4", "type": "server:breakpoints:update", "correlationId": "c4", "payload": ["rules": [[
            "id": "b1", "enabled": true, "method": "POST", "urlPattern": "/echo$", "stage": "request",
        ]]]])
        waitFor(desktop, type("client:command_ack") { _, id in id == "c4" })
        let answer = expectation(description: "edited response")
        var editedBody = ""
        URLSession.shared.dataTask(with: post) { data, _, _ in
            editedBody = String(decoding: data ?? Data(), as: UTF8.self)
            answer.fulfill()
        }.resume()
        let hit = waitFor(desktop, type("client:breakpoint:hit"))
        let hitPayload = hit["payload"] as? [String: Any] ?? [:]
        XCTAssertEqual((hitPayload["request"] as? [String: Any])?["body"] as? String, "{\"n\":1}")
        desktop.send(["id": "c5", "type": "server:breakpoint:resume", "correlationId": "c5", "payload": [
            "hitId": hitPayload["hitId"] ?? "", "action": "continue",
            "request": ["method": "POST", "url": "http://127.0.0.1:\(echo.port)/edited", "headers": ["Content-Type": "application/json"],
                        "body": "{\"n\":2}"],
        ]])
        wait(for: [answer], timeout: 5)
        XCTAssertEqual(decodeJSON(editedBody)?["body"] as? String, "{\"n\":2}")
        XCTAssertEqual(decodeJSON(editedBody)?["path"] as? String, "/edited")

        // Replay of the first POST, from the raw request the SDK kept.
        let requestId = started["requestId"] as? String ?? ""
        desktop.send(["id": "c6", "type": "server:breakpoints:update", "correlationId": "c6", "payload": ["rules": []]])
        desktop.send(["id": "c7", "type": "server:network:replay", "correlationId": "c7",
                      "payload": ["requestId": requestId, "method": "POST", "url": "", "edited": false]])
        waitFor(desktop, type("client:command_ack") { _, id in id == "c7" })
        waitFor(desktop, type("client:network:request_complete") { payload, _ in
            payload["replayOf"] as? String == requestId && payload["statusCode"] as? Int == 200
        })
    }

    func testAWrongPairingProofKeepsEverythingOnTheDevice() throws {
        let desktop = try FakeDesktop(pairingCode: "OTHER-CODE")
        DevConnect.start(appName: "E2E", host: "127.0.0.1", port: desktop.port, pairingCode: "K7QM-2PXA",
                         enabled: true, options: quiet)
        DevConnect.log("secret")
        waitFor(desktop, type("client:handshake"))
        // The retry (after ~1 s) is closed at hello, without a handshake.
        let deadline = Date().addingTimeInterval(4)
        while desktop.connections < 2, Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        XCTAssertGreaterThanOrEqual(desktop.connections, 2)
        XCTAssertEqual(desktop.messages.map { $0["type"] as? String ?? "" }, ["client:handshake"])
    }

    func testStdioAndUserDefaultsReachTheDesktop() throws {
        let desktop = try FakeDesktop(pairingCode: "K7QM-2PXA")
        var options = quiet
        options.captureStdio = true
        DevConnect.start(appName: "E2E", host: "127.0.0.1", port: desktop.port, enabled: true, options: options)
        let key = "dc-test-\(UUID().uuidString)"
        defer { UserDefaults.standard.removeObject(forKey: key) }

        print("hello from stdout")
        waitFor(desktop, type("client:log") { payload, _ in
            payload["message"] as? String == "hello from stdout" && payload["tag"] as? String == "stdout"
        })

        DevConnect.observeUserDefaults()
        UserDefaults.standard.set(42, forKey: key)
        waitFor(desktop, type("client:storage:operation") { payload, _ in
            payload["key"] as? String == key && payload["operation"] as? String == "write" && payload["value"] as? Int == 42
        })
        desktop.send(["id": "s1", "type": "server:storage:write", "correlationId": "s1",
                      "payload": ["storageType": "user_defaults", "key": key, "value": ["a": [1, NSNull()]]]])
        waitFor(desktop, type("client:command_ack") { _, id in id == "s1" })
        XCTAssertEqual(UserDefaults.standard.dictionary(forKey: key)?["a"] as? [Int], [1])
        let all = waitFor(desktop, type("client:storage:all_data") { _, id in id == "s1" })
        XCTAssertNotNil(((all["payload"] as? [String: Any])?["entries"] as? [String: Any])?[key])
        desktop.send(["id": "s2", "type": "server:storage:delete", "correlationId": "s2",
                      "payload": ["storageType": "user_defaults", "key": key]])
        waitFor(desktop, type("client:storage:operation") { payload, _ in
            payload["key"] as? String == key && payload["operation"] as? String == "delete"
        })
        XCTAssertNil(UserDefaults.standard.object(forKey: key))

        DevConnect.keychainReporter.reportWrite("token", value: "secret")
        waitFor(desktop, type("client:storage:operation") { payload, _ in
            payload["storageType"] as? String == "secure_storage" && payload["value"] as? String == "***"
        })
    }

    func testABracketedIPv6HostConnects() throws {
        let desktop = try FakeDesktop(pairingCode: "K7QM-2PXA")
        DevConnect.start(appName: "E2E", host: " [::ffff:127.0.0.1] ", port: desktop.port, enabled: true, options: quiet)
        let handshake = waitFor(desktop, type("client:handshake"))
        XCTAssertEqual((handshake["payload"] as? [String: Any])?["trust"] as? String, "none")
    }

    func testRegisteredSecureStoresAreListedMasked() throws {
        let desktop = try FakeDesktop(pairingCode: "K7QM-2PXA")
        DevConnect.start(appName: "E2E", host: "127.0.0.1", port: desktop.port, enabled: true, options: quiet)
        DevConnect.registerStorage("keychain:vault", adapter: MemoryStore(values: ["pin": "1234"]))
        DevConnect.registerStorage("cache", adapter: MemoryStore(values: ["theme": "dark"]))
        waitFor(desktop, type("client:custom:commands"))
        desktop.send(["id": "k1", "type": "server:storage:request_all", "correlationId": "k1", "payload": [:]])
        let vault = waitFor(desktop, type("client:storage:all_data") { payload, id in
            id == "k1" && payload["storageType"] as? String == "keychain:vault"
        })
        XCTAssertEqual((vault["payload"] as? [String: Any])?["entries"] as? [String: String], ["pin": "***"])
        let cache = waitFor(desktop, type("client:storage:all_data") { payload, id in
            id == "k1" && payload["storageType"] as? String == "cache"
        })
        XCTAssertEqual((cache["payload"] as? [String: Any])?["entries"] as? [String: String], ["theme": "dark"])
    }

    func testACapturedEphemeralSessionKeepsItsCookies() throws {
        let desktop = try FakeDesktop(pairingCode: "K7QM-2PXA")
        let echo = try EchoServer()
        DevConnect.start(appName: "E2E", host: "127.0.0.1", port: desktop.port, enabled: true, options: quiet)
        DevConnect.enableNetworkCapture()
        let origin = "http://127.0.0.1:\(echo.port)"
        let name = "dc\(UUID().uuidString.prefix(8))"
        let shared = HTTPCookieStorage.shared
        defer { shared.cookies?.filter { $0.name == name }.forEach(shared.deleteCookie) }
        let ephemeral = URLSession(configuration: .ephemeral)
        defer { ephemeral.invalidateAndCancel() }

        XCTAssertEqual(try fetch(URLRequest(url: URL(string: "\(origin)/set-cookie/\(name)=1")!), on: ephemeral).status, 200)
        waitFor(desktop, type("client:network:request_complete") { payload, _ in
            (payload["url"] as? String)?.hasSuffix("/set-cookie/\(name)=1") == true
        })
        XCTAssertEqual(ephemeral.configuration.httpCookieStorage?.cookies?.map(\.name), [name])
        XCTAssertFalse(shared.cookies?.contains { $0.name == name } ?? false)
        let again = try fetch(URLRequest(url: URL(string: "\(origin)/echo")!), on: ephemeral)
        XCTAssertEqual(decodeJSON(again.body)?["cookie"] as? String, "\(name)=1")
        let plain = try fetch(URLRequest(url: URL(string: "\(origin)/echo")!))
        XCTAssertFalse((decodeJSON(plain.body)?["cookie"] as? String ?? "").contains(name), "URLSession.shared sent it")
    }

    func testATrustOneSessionGrantsStaysInThatSession() throws {
        guard #available(macOS 15, iOS 18, *) else { throw XCTSkip("in-memory PKCS#12 import needs macOS 15 / iOS 18") }
        let desktop = try FakeDesktop(pairingCode: "K7QM-2PXA")
        let server = try EchoServer(identity: selfSignedIdentity())
        DevConnect.start(appName: "E2E", host: "127.0.0.1", port: desktop.port, enabled: true, options: quiet)
        DevConnect.enableNetworkCapture()
        let request = URLRequest(url: URL(string: "https://127.0.0.1:\(server.port)/echo")!)
        let trusting = URLSession(configuration: .default, delegate: TrustEverything(), delegateQueue: nil)
        let plain = URLSession(configuration: .default)
        defer { [trusting, plain].forEach { $0.invalidateAndCancel() } }

        XCTAssertEqual(try fetch(request, on: trusting).status, 200)
        waitFor(desktop, type("client:network:request_complete") { payload, _ in
            payload["url"] as? String == request.url?.absoluteString && payload["statusCode"] as? Int == 200
        })
        XCTAssertEqual(try fetch(request, on: plain).error?.code, .serverCertificateUntrusted)
        XCTAssertEqual(try fetch(request).error?.code, .serverCertificateUntrusted)
    }

    private func fetch(_ request: URLRequest, on session: URLSession = .shared) throws
        -> (status: Int, body: String, error: URLError?) {
        let done = expectation(description: "response")
        var result: (Int, String, URLError?) = (0, "", nil)
        session.dataTask(with: request) { data, response, error in
            result = ((response as? HTTPURLResponse)?.statusCode ?? 0, String(decoding: data ?? Data(), as: UTF8.self),
                      error as? URLError)
            done.fulfill()
        }.resume()
        wait(for: [done], timeout: 5)
        return result
    }
}

/// Accepts any server certificate, as an app talking to a self-signed dev server does.
private final class TrustEverything: NSObject, URLSessionDelegate {
    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        guard let trust = challenge.protectionSpace.serverTrust else { return completionHandler(.performDefaultHandling, nil) }
        completionHandler(.useCredential, URLCredential(trust: trust))
    }
}

/// A key-value store kept in memory.
private final class MemoryStore: StorageAdapter {
    private var values: [String: Any]

    init(values: [String: Any]) {
        self.values = values
    }

    func all() throws -> [String: Any] { values }
    func set(_ key: String, value: Any?) throws { values[key] = value }
    func remove(_ key: String) throws { values[key] = nil }
    func clear() throws { values = [:] }
}
