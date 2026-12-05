@testable import DevConnect
import XCTest

/// Records what the client sends instead of using a network.
final class FakeSocket: Socket {
    var sent: [[String: Any]] = []
    var closed = false

    func send(_ text: String) {
        sent.append(decodeJSON(text) ?? [:])
    }

    func close() {
        closed = true
    }

    var types: [String] { sent.map { $0["type"] as? String ?? "" } }

    func payload(_ index: Int) -> [String: Any] {
        sent[index]["payload"] as? [String: Any] ?? [:]
    }
}

final class ClientTests: XCTestCase {
    private let machineId = "6b1f0c2e-9a4d-4e7b-8c3a-2d1e0f9b8a7c"

    private func makeClient(pairingCode: String? = nil) -> Client {
        Client(deviceId: "dev-1", deviceInfo: ["deviceId": "dev-1", "platform": "ios"], pairingCode: pairingCode)
    }

    private func text(_ type: String, _ payload: [String: Any] = [:], id: String? = nil) -> String {
        var message: [String: Any] = ["type": type, "payload": payload]
        if let id { message["id"] = id }
        return encodeJSON(message)!
    }

    private func hello(_ client: Client, capabilities: [String] = Client.capabilities, heartbeatMs: Int? = 10000) {
        var payload: [String: Any] = ["version": "2.0.0", "machineId": machineId, "capabilities": capabilities]
        if let heartbeatMs { payload["heartbeatMs"] = heartbeatMs }
        client.receive(text("server:hello", payload))
    }

    private func ack(_ client: Client, proof: String? = nil) {
        var payload: [String: Any] = ["sessionId": "s", "deviceId": "dev-1-2", "heartbeatMs": 10000]
        if let proof { payload["pairingProof"] = proof }
        client.receive(text("server:handshake_ack", payload))
    }

    private func validProof(_ client: Client, code: String) -> String {
        Crypto.hmacSHA256Hex(key: code, message: client.nonce + ":" + machineId)
    }

    /// A session through hello and ack on [host], returning its socket.
    private func establish(_ client: Client, host: String, capabilities: [String] = Client.capabilities) -> FakeSocket {
        let socket = FakeSocket()
        client.attach(socket, host: host)
        hello(client, capabilities: capabilities)
        ack(client, proof: client.pairingCode.map { validProof(client, code: $0) })
        return socket
    }

    func testTrustLevels() {
        for host in ["localhost", "127.0.0.1", "::1", "[::1]", "10.0.2.2", "10.0.3.2"] {
            XCTAssertEqual(Client.trust(for: host, hasPairingCode: false), "loopback", host)
        }
        XCTAssertEqual(Client.trust(for: "192.168.1.20", hasPairingCode: true), "pairing")
        XCTAssertEqual(Client.trust(for: "192.168.1.20", hasPairingCode: false), "none")
    }

    func testHandshakeCarriesNonceCapabilitiesAndTrust() {
        let client = makeClient(pairingCode: "K7QM-2PXA")
        let socket = FakeSocket()
        client.attach(socket, host: "192.168.1.20")
        hello(client)
        XCTAssertEqual(socket.types, ["client:handshake"])
        let payload = socket.payload(0)
        let nonce = payload["nonce"] as? String ?? ""
        XCTAssertNotNil(nonce.range(of: "^[0-9a-f]{32}$", options: .regularExpression))
        XCTAssertEqual(payload["capabilities"] as? [String], Client.capabilities)
        XCTAssertEqual(payload["trust"] as? String, "pairing")
        XCTAssertEqual((payload["deviceInfo"] as? [String: Any])?["platform"] as? String, "ios")
        XCTAssertEqual(client.heartbeatMs, 10000)
    }

    func testValidProofEstablishesTrustedSessionThenFlushes() {
        let client = makeClient(pairingCode: "K7QM-2PXA")
        client.enqueue(type: "client:log", text: envelope(type: "client:log", deviceId: "dev-1", payload: ["message": "early"])!)
        let socket = FakeSocket()
        client.attach(socket, host: "192.168.1.20")
        hello(client)
        XCTAssertEqual(socket.types, ["client:handshake"], "nothing but the handshake before the proof")
        ack(client, proof: validProof(client, code: "K7QM-2PXA").uppercased())
        XCTAssertEqual(client.phase, .established)
        XCTAssertTrue(client.trusted)
        XCTAssertEqual(client.effectiveDeviceId, "dev-1-2")
        XCTAssertEqual(socket.types, ["client:handshake", "client:log"])
        XCTAssertEqual(client.outbox.items.count, 0)
    }

    func testWrongOrMissingProofClosesAndSkipsTheHostForTheProcess() {
        for proof in [nil, String(repeating: "0", count: 64)] {
            let client = makeClient(pairingCode: "K7QM-2PXA")
            client.enqueue(type: "client:log", text: envelope(type: "client:log", deviceId: "dev-1", payload: [:])!)
            let socket = FakeSocket()
            client.attach(socket, host: "192.168.1.20")
            hello(client)
            ack(client, proof: proof)
            XCTAssertTrue(socket.closed)
            XCTAssertEqual(socket.types, ["client:handshake"], "no queue flush, no events")
            XCTAssertEqual(client.phase, .closed)
            XCTAssertTrue(client.rejected.contains("192.168.1.20|\(machineId)"))
            XCTAssertEqual(client.outbox.items.count, 1, "the queued event waits for a good desktop")

            // Same host and machine later: closed at hello, no handshake.
            let again = FakeSocket()
            client.attach(again, host: "192.168.1.20")
            hello(client)
            XCTAssertTrue(again.closed)
            XCTAssertTrue(again.sent.isEmpty)
        }
    }

    func testUntrustedSessionRefusesCommandsAndMasksCredentialHeaders() {
        let client = makeClient()
        var commands: [String] = []
        client.onCommand = { type, _, _ in commands.append(type) }
        let socket = establish(client, host: "192.168.1.20")
        XCTAssertEqual(client.trust, "none")
        XCTAssertFalse(client.trusted)

        client.receive(text("server:storage:clear", ["storageType": "user_defaults"], id: "cmd-1"))
        XCTAssertTrue(commands.isEmpty)
        let reply = socket.sent.last ?? [:]
        XCTAssertEqual(reply["type"] as? String, "client:command_rejected")
        XCTAssertEqual(reply["correlationId"] as? String, "cmd-1")
        XCTAssertEqual(reply["payload"] as? [String: String], ["command": "server:storage:clear", "reason": "not_paired"])

        let event = envelope(type: "client:network:request_complete", deviceId: "dev-1", payload: [
            "requestHeaders": ["Authorization": "Bearer t", "cookie": "a=1", "X-Api-Key": "k", "Accept": "*/*"],
            "responseHeaders": ["Set-Cookie": "b=2", "X-AUTH-TOKEN": "x", "Content-Type": "text/plain"],
        ])!
        client.enqueue(type: "client:network:request_complete", text: event)
        let sent = socket.payload(socket.sent.count - 1)
        XCTAssertEqual(sent["requestHeaders"] as? [String: String], [
            "Authorization": "[REDACTED]", "cookie": "[REDACTED]", "X-Api-Key": "[REDACTED]", "Accept": "*/*",
        ])
        XCTAssertEqual(sent["responseHeaders"] as? [String: String], [
            "Set-Cookie": "[REDACTED]", "X-AUTH-TOKEN": "[REDACTED]", "Content-Type": "text/plain",
        ])
    }

    func testLoopbackSessionRunsCommandsWithCorrelationAndKeepsHeaders() {
        let client = makeClient()
        var commands: [(String, String?)] = []
        client.onCommand = { type, _, correlationId in commands.append((type, correlationId)) }
        let socket = establish(client, host: "127.0.0.1")
        XCTAssertTrue(client.trusted)

        var command: [String: Any] = ["type": "server:open_url", "id": "m-1", "correlationId": "c-1", "payload": ["url": "x"]]
        client.receive(encodeJSON(command)!)
        command["correlationId"] = nil
        command["id"] = "m-2"
        client.receive(encodeJSON(command)!)
        XCTAssertEqual(commands.map(\.0), ["server:open_url", "server:open_url"])
        XCTAssertEqual(commands.map(\.1), ["c-1", "m-2"])

        let event = envelope(type: "client:network:request_start", deviceId: "dev-1", payload: [
            "requestHeaders": ["Authorization": "Bearer t"],
        ])!
        client.enqueue(type: "client:network:request_start", text: event)
        XCTAssertEqual(socket.payload(socket.sent.count - 1)["requestHeaders"] as? [String: String], ["Authorization": "Bearer t"])
    }

    func testPingIsAnsweredWithPong() {
        let client = makeClient()
        let socket = establish(client, host: "127.0.0.1")
        client.receive(text("server:ping", ["t": 1234]))
        XCTAssertEqual(socket.types.last, "client:pong")
        XCTAssertEqual(socket.payload(socket.sent.count - 1)["t"] as? Int, 1234)
    }

    func testSilenceForThreeHeartbeatsOnlyWhenTheDesktopHasOne() {
        let client = makeClient()
        let socket = FakeSocket()
        client.attach(socket, host: "127.0.0.1")
        hello(client, heartbeatMs: nil)
        XCTAssertFalse(client.isSilent(now: Date().addingTimeInterval(3600)), "older desktop: never times out")

        let newer = makeClient()
        newer.attach(FakeSocket(), host: "127.0.0.1")
        hello(newer, heartbeatMs: 100)
        XCTAssertFalse(newer.isSilent(now: Date().addingTimeInterval(0.2)))
        XCTAssertTrue(newer.isSilent(now: Date().addingTimeInterval(0.4)))
    }

    func testBigMessagesGoInAckedChunksInOrder() {
        let client = makeClient()
        let socket = establish(client, host: "127.0.0.1")
        let big = envelope(type: "client:log", deviceId: "dev-1", payload: ["message": String(repeating: "é", count: 300_000)])!
        client.enqueue(type: "client:log", text: big)
        client.enqueue(type: "client:log", text: envelope(type: "client:log", deviceId: "dev-1", payload: ["message": "after"])!)
        XCTAssertEqual(socket.types.last, "client:chunk")
        let firstChunks = socket.types.filter { $0 == "client:chunk" }.count
        XCTAssertEqual(firstChunks, 1, "one chunk at a time")

        var data = ""
        for _ in 0..<20 {
            let chunk = socket.payload(socket.sent.count - 1)
            XCTAssertEqual(socket.types.last, "client:chunk")
            data += chunk["data"] as? String ?? ""
            client.receive(text("server:chunk_ack", ["id": chunk["id"] as? String ?? ""]))
            if chunk["last"] as? Bool == true { break }
        }
        XCTAssertEqual(data, big)
        XCTAssertEqual(socket.types.last, "client:log", "the next message waits for the last ack")
        XCTAssertEqual(socket.payload(socket.sent.count - 1)["message"] as? String, "after")
    }

    func testBigMessagesGoWholeWhenTheDesktopCantTakeChunks() {
        let client = makeClient()
        let socket = establish(client, host: "127.0.0.1", capabilities: [])
        let big = envelope(type: "client:log", deviceId: "dev-1", payload: ["message": String(repeating: "a", count: 300_000)])!
        client.enqueue(type: "client:log", text: big)
        XCTAssertEqual(socket.types.last, "client:log")
    }

    func testSplitKeepsCharactersWhole() {
        let text = String(repeating: "aé😀", count: 1000)
        let pieces = Client.split(text, maxBytes: 7)
        XCTAssertEqual(pieces.joined(), text)
        XCTAssertTrue(pieces.allSatisfy { $0.utf8.count <= 7 })
    }
}
