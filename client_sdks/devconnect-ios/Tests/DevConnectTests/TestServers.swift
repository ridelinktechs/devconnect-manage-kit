@testable import DevConnect
import Foundation
import Network

/// A desktop speaking protocol v2 on a loopback WebSocket (an ephemeral port):
/// hello with heartbeat and chunk support, an ack proving [pairingCode], acks
/// for chunks it joins back together. Everything runs on [queue].
final class FakeDesktop {
    static let machineId = "6b1f0c2e-9a4d-4e7b-8c3a-2d1e0f9b8a7c"

    let queue = DispatchQueue(label: "fake-desktop")
    let pairingCode: String
    private let listener: NWListener
    private var connection: NWConnection?
    private var received: [[String: Any]] = []
    private var chunks: [String: String] = [:]
    private var chunkCount = 0
    private var connectionCount = 0

    init(pairingCode: String) throws {
        self.pairingCode = pairingCode
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        parameters.defaultProtocolStack.applicationProtocols.insert(NWProtocolWebSocket.Options(), at: 0)
        listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
        try startListening(listener, on: queue)
    }

    deinit {
        listener.cancel()
        connection?.cancel()
    }

    var port: Int { Int(listener.port?.rawValue ?? 0) }
    var messages: [[String: Any]] { queue.sync { received } }
    var chunksReceived: Int { queue.sync { chunkCount } }
    var connections: Int { queue.sync { connectionCount } }

    func send(_ message: [String: Any]) {
        queue.async {
            guard let connection = self.connection, let data = try? JSONSerialization.data(withJSONObject: message) else { return }
            let context = NWConnection.ContentContext(identifier: "text", metadata: [NWProtocolWebSocket.Metadata(opcode: .text)])
            connection.send(content: data, contentContext: context, isComplete: true, completion: .idempotent)
        }
    }

    private func accept(_ connection: NWConnection) {
        self.connection?.cancel()
        self.connection = connection
        connectionCount += 1
        connection.start(queue: queue)
        send(["id": "hello", "type": "server:hello", "deviceId": "server", "timestamp": 0, "payload": [
            "version": "2.0.0", "machineId": Self.machineId, "heartbeatMs": 10000,
            "capabilities": ["heartbeat", "pairing", "correlation", "ack", "breakpoints", "chunk"],
        ]])
        receive(on: connection)
    }

    private func receive(on connection: NWConnection) {
        connection.receiveMessage { [weak self] data, _, _, error in
            guard let self, error == nil else { return }
            if let data, let message = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
                self.handle(message)
            }
            self.receive(on: connection)
        }
    }

    private func handle(_ message: [String: Any]) {
        let payload = message["payload"] as? [String: Any] ?? [:]
        switch message["type"] as? String {
        case "client:chunk":
            let id = payload["id"] as? String ?? ""
            chunkCount += 1
            chunks[id, default: ""] += payload["data"] as? String ?? ""
            send(["type": "server:chunk_ack", "payload": ["id": id]])
            if payload["last"] as? Bool == true, let whole = chunks.removeValue(forKey: id), let joined = decodeJSON(whole) {
                received.append(joined)
            }
        case "client:handshake":
            received.append(message)
            let nonce = payload["nonce"] as? String ?? ""
            send(["id": "ack", "type": "server:handshake_ack", "deviceId": "server", "timestamp": 0, "payload": [
                "sessionId": "s1", "deviceId": message["deviceId"] ?? "", "heartbeatMs": 10000,
                "pairingProof": Crypto.hmacSHA256Hex(key: pairingCode, message: nonce + ":" + Self.machineId),
            ]])
        default:
            received.append(message)
        }
    }
}

/// An HTTP/1.1 server on loopback that answers every request with JSON
/// echoing its method, path and body.
final class EchoServer {
    private let queue = DispatchQueue(label: "echo-server")
    private let listener: NWListener

    init() throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { [weak self] connection in self?.serve(connection) }
        try startListening(listener, on: queue)
    }

    deinit {
        listener.cancel()
    }

    var port: Int { Int(listener.port?.rawValue ?? 0) }

    private func serve(_ connection: NWConnection) {
        connection.start(queue: queue)
        read(connection, Data())
    }

    private func read(_ connection: NWConnection, _ buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, done, error in
            guard let self, error == nil else { return connection.cancel() }
            let request = buffer + (data ?? Data())
            guard let split = request.range(of: Data("\r\n\r\n".utf8)) else {
                return done ? connection.cancel() : self.read(connection, request)
            }
            let head = String(decoding: request[..<split.lowerBound], as: UTF8.self)
            let length = head.split(separator: "\r\n").compactMap { line -> Int? in
                let parts = line.split(separator: ":", maxSplits: 1)
                guard parts.count == 2, parts[0].lowercased() == "content-length" else { return nil }
                return Int(parts[1].trimmingCharacters(in: .whitespaces))
            }.first ?? 0
            let body = request[split.upperBound...]
            guard body.count >= length || done else { return self.read(connection, request) }
            let line = head.split(separator: " ")
            let echo = encodeJSON([
                "method": line.first.map(String.init) ?? "", "path": line.dropFirst().first.map(String.init) ?? "",
                "body": String(decoding: body, as: UTF8.self),
            ]) ?? "{}"
            let response = "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: \(echo.utf8.count)\r\n"
                + "Connection: close\r\n\r\n" + echo
            connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in connection.cancel() })
        }
    }
}

/// Starts [listener] and waits until it has its port.
private func startListening(_ listener: NWListener, on queue: DispatchQueue) throws {
    let ready = DispatchSemaphore(value: 0)
    var failure: Error?
    listener.stateUpdateHandler = { state in
        switch state {
        case .ready: ready.signal()
        case .failed(let error):
            failure = error
            ready.signal()
        default: break
        }
    }
    listener.start(queue: queue)
    _ = ready.wait(timeout: .now() + 5)
    if let failure { throw failure }
}
