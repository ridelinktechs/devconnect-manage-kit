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
/// echoing its method, path, body and Cookie header, keeping the connection
/// open; `/set-cookie/<name=value>` also sets that cookie. With [identity] it
/// speaks TLS.
final class EchoServer {
    private let queue = DispatchQueue(label: "echo-server")
    private let listener: NWListener

    init(identity: SecIdentity? = nil) throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        if let identity, let local = sec_identity_create(identity) {
            let tls = NWProtocolTLS.Options()
            sec_protocol_options_set_local_identity(tls.securityProtocolOptions, local)
            parameters.defaultProtocolStack.applicationProtocols.insert(tls, at: 0)
        }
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
            let lines = String(decoding: request[..<split.lowerBound], as: UTF8.self).split(separator: "\r\n")
            var headers: [String: String] = [:]
            for line in lines.dropFirst() {
                let parts = line.split(separator: ":", maxSplits: 1)
                if parts.count == 2 { headers[parts[0].lowercased()] = parts[1].trimmingCharacters(in: .whitespaces) }
            }
            let body = request[split.upperBound...]
            guard body.count >= Int(headers["content-length"] ?? "") ?? 0 || done else { return self.read(connection, request) }
            let line = lines.first?.split(separator: " ") ?? []
            let path = line.dropFirst().first.map(String.init) ?? ""
            let echo = encodeJSON([
                "method": line.first.map(String.init) ?? "", "path": path,
                "body": String(decoding: body, as: UTF8.self), "cookie": headers["cookie"] ?? "",
            ]) ?? "{}"
            let cookie = path.hasPrefix("/set-cookie/") ? "Set-Cookie: \(path.dropFirst(12)); Path=/\r\n" : ""
            let response = "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: \(echo.utf8.count)\r\n"
                + cookie + "\r\n" + echo
            connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in self.read(connection, Data()) })
        }
    }
}

/// A self-signed identity for 127.0.0.1 (P-256, valid until 2126), imported
/// into memory only.
@available(macOS 15, iOS 18, *)
func selfSignedIdentity() throws -> SecIdentity {
    let p12 = Data(base64Encoded: """
        MIIDegIBAzCCAzgGCSqGSIb3DQEHAaCCAykEggMlMIIDITCCAhcGCSqGSIb3DQEHBqCCAggwggIEAgEAMIIB/QYJKoZIhvcNAQcB
        MBwGCiqGSIb3DQEMAQMwDgQI/41BPWCIObECAggAgIIB0BOO9ZXbV510yUyCHrqOMvQrSor860gV5ZheQpfqFRfPAXE0g1vdpClD
        frmuJ3MTu6TA9LXWHMsZ1aVimf32F+MWqTJnrdSSiQWNWbcj81SrO1yl5kTTTBZijCuBqRSfQjS4quvGXEIzwiDEgeFAPdd+8pAa
        qa/dhICbA7FKMw2ZzmjUZV9IizlDsdyRf9XY8FGSDR76qhFrKC5RcGos0TuIou7wndIfckUH4C4NOxW7lQ30gfhr4dVK3l7ddPTV
        doOBNcq5+PRjGK7WGArzgEcw2OzaAQRS2BaGTxxJ/9bhTlABC7aHGP5sfCFugZB6tfBUlK0nfvyzDS7OksxaaUiofKWUtdvbrd/r
        A55oUsqH0+lLOayzR6zDJP6iIyg80egdA2LDAcxC5xkAt/8cscfCnSz+fUFlA+4jRMSZNUrxoO7pOdzKsuSU/kZQK6o8f7c9uUsV
        pqf1Sv9JCV1emmmxQ6AAu3SSL7WhTHNm6364sCPftQogWrNNHM8nD0bChnCz+RYAjbFd7fr8ouZBxILx7j5DZJs9fEdoVl425/Ob
        GUUOFuSiNYrxUDPUCjZNdzNONIBS5uS97cMgXt/yD/XNfgFe5/nBWBlirS4KR7DvMIIBAgYJKoZIhvcNAQcBoIH0BIHxMIHuMIHr
        BgsqhkiG9w0BDAoBAqCBtDCBsTAcBgoqhkiG9w0BDAEDMA4ECO5IKKZS5dxxAgIIAASBkDEWlomzxwU3gCIEJr0FxCt4aJT1YYv8
        60AkAtxjl2Q+tXRw0rqtsFM8bVGN0VmJzzRJ6nINcyAkPGmKD3MI3P4l75o7ruD/8g82K9copg+vZPXFwa8Z6DH7jHfgbEZ6+40Z
        QVSj7jVYg600kampyHvGUEV1dXIh+0Oo3W9Zwx0msPzJZRkG2CCaKh5Frk7TZDElMCMGCSqGSIb3DQEJFTEWBBSCz2RqaQN6Txtw
        Tt+hRW5ZaNyXpTA5MCEwCQYFKw4DAhoFAAQU55KyFCRI2RghxnFT1FC3J8hGEwIEEAIRJWukigNpPu9LKWVAICoCAggA
        """, options: .ignoreUnknownCharacters) ?? Data()
    var items: CFArray?
    let options = [kSecImportExportPassphrase: "devconnect", kSecImportToMemoryOnly: true] as CFDictionary
    let status = SecPKCS12Import(p12 as CFData, options, &items)
    guard status == errSecSuccess, let first = (items as? [[String: Any]])?.first,
          let identity = first[kSecImportItemIdentity as String] else {
        throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
    }
    return identity as! SecIdentity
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
