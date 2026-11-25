import Foundation

/// What [Client] needs from a socket to the desktop.
protocol Socket: AnyObject {
    func send(_ text: String)
    func close()
}

/// Protocol v2 for one desktop connection at a time: hello → handshake → ack
/// with the pairing check, then the outbox (which outlives connections) goes
/// out, big messages in acked chunks. Not thread-safe: the owner calls it from
/// one queue.
final class Client {
    enum Phase { case closed, awaitingHello, awaitingAck, established }

    static let capabilities = ["heartbeat", "pairing", "correlation", "ack", "breakpoints", "chunk"]
    static let chunkBytes = 256 * 1024
    static let chunkAckTimeout: TimeInterval = 15

    private static let loopbackHosts: Set<String> = ["localhost", "127.0.0.1", "::1", "10.0.2.2", "10.0.3.2"]
    static let sensitiveHeaders: Set<String> = [
        "authorization", "proxy-authorization", "cookie", "set-cookie", "x-api-key", "x-auth-token",
    ]

    let deviceId: String
    let deviceInfo: [String: Any]
    let pairingCode: String?
    var outbox = Outbox()

    private(set) var phase = Phase.closed
    private(set) var host = ""
    private(set) var nonce = ""
    private(set) var trust = "none"
    private(set) var trusted = false
    private(set) var machineId: String?
    private(set) var serverCapabilities: Set<String> = []
    private(set) var heartbeatMs: Int?
    private(set) var effectiveDeviceId: String?
    private(set) var lastReceived = Date()
    /// `host|machineId` pairs that failed the pairing check; skipped for the process lifetime.
    private(set) var rejected: Set<String> = []
    private var socket: Socket?
    private var chunk: Chunk?

    /// A `server:*` command the session may run: type, payload, correlationId.
    var onCommand: ((String, [String: Any], String?) -> Void)?
    /// Runs a block later on the owner's queue (chunk ack timeouts).
    var schedule: (TimeInterval, @escaping () -> Void) -> Void = { _, _ in }

    private struct Chunk {
        let id: String
        let seq: Int
        let pieces: [String]
        var next = 0
    }

    init(deviceId: String, deviceInfo: [String: Any], pairingCode: String?) {
        self.deviceId = deviceId
        self.deviceInfo = deviceInfo
        self.pairingCode = pairingCode
    }

    /// `loopback` for this machine (or an Android emulator's host alias), else
    /// `pairing` when the app has a pairing code, else `none`.
    static func trust(for host: String, hasPairingCode: Bool) -> String {
        let bare = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        if loopbackHosts.contains(bare) { return "loopback" }
        return hasPairingCode ? "pairing" : "none"
    }

    func attach(_ socket: Socket, host: String) {
        self.socket = socket
        self.host = host
        phase = .awaitingHello
        nonce = Crypto.nonce()
        trust = Self.trust(for: host, hasPairingCode: pairingCode != nil)
        trusted = false
        machineId = nil
        serverCapabilities = []
        heartbeatMs = nil
        effectiveDeviceId = nil
        chunk = nil
        lastReceived = Date()
    }

    func detach() {
        socket = nil
        phase = .closed
        trusted = false
        chunk = nil
    }

    func enqueue(type: String, text: String) {
        outbox.append(type: type, text: text)
        pump()
    }

    /// Nothing came from the desktop for 3 heartbeats; never with an older
    /// desktop that announces no heartbeat.
    func isSilent(now: Date = Date()) -> Bool {
        guard let heartbeatMs else { return false }
        return now.timeIntervalSince(lastReceived) * 1000 > Double(3 * heartbeatMs)
    }

    func receive(_ text: String) {
        lastReceived = Date()
        guard let json = decodeJSON(text), let type = json["type"] as? String else { return }
        let payload = json["payload"] as? [String: Any] ?? [:]
        switch type {
        case "server:hello":
            hello(payload)
        case "server:handshake_ack":
            acknowledged(payload)
        case "server:ping":
            guard phase == .established else { return }
            sendNow("client:pong", ["t": payload["t"] ?? nowMs()])
        case "server:chunk_ack":
            if let id = payload["id"] as? String { chunkAcked(id) }
        default:
            // hello, handshake_ack, ping and chunk_ack above are all an untrusted session gets.
            guard type.hasPrefix("server:"), phase == .established else { return }
            let correlationId = json["correlationId"] as? String ?? json["id"] as? String
            guard trusted else {
                sendNow("client:command_rejected", ["command": type, "reason": "not_paired"], correlationId)
                return
            }
            onCommand?(type, payload, correlationId)
        }
    }

    private var rejectionKey: String { "\(host)|\(machineId ?? "")" }

    private func hello(_ payload: [String: Any]) {
        guard phase == .awaitingHello else { return }
        machineId = payload["machineId"] as? String
        heartbeatMs = Self.positiveInt(payload["heartbeatMs"])
        serverCapabilities = Set(payload["capabilities"] as? [String] ?? [])
        if rejected.contains(rejectionKey) {
            close()
            return
        }
        phase = .awaitingAck
        sendNow("client:handshake", [
            "deviceInfo": deviceInfo,
            "nonce": nonce,
            "capabilities": Self.capabilities,
            "trust": trust,
        ])
    }

    private func acknowledged(_ payload: [String: Any]) {
        guard phase == .awaitingAck else { return }
        if let ms = Self.positiveInt(payload["heartbeatMs"]) { heartbeatMs = ms }
        effectiveDeviceId = payload["deviceId"] as? String
        if let pairingCode {
            let expected = Crypto.hmacSHA256Hex(key: pairingCode, message: nonce + ":" + (machineId ?? ""))
            guard let proof = payload["pairingProof"] as? String,
                  Crypto.constantTimeEqual(proof.lowercased(), expected) else {
                rejected.insert(rejectionKey)
                NSLog("DevConnect: %@ failed the pairing check", host)
                close()
                return
            }
        }
        trusted = trust != "none" // loopback, or pairing with the proof checked above
        phase = .established
        pump()
    }

    private func close() {
        let socket = self.socket
        detach()
        socket?.close()
    }

    /// Sends a control reply ahead of the outbox; it carries no captured data.
    private func sendNow(_ type: String, _ payload: [String: Any], _ correlationId: String? = nil) {
        guard let text = envelope(type: type, deviceId: deviceId, payload: payload, correlationId: correlationId) else { return }
        socket?.send(text)
    }

    private func pump() {
        guard phase == .established, let socket else { return }
        while chunk == nil, let item = outbox.first {
            let text = trusted ? item.text : Self.masked(type: item.type, text: item.text)
            if text.utf8.count > Self.chunkBytes, serverCapabilities.contains("chunk") {
                chunk = Chunk(id: UUID().uuidString, seq: item.seq, pieces: Self.split(text, maxBytes: Self.chunkBytes))
                sendNextChunk()
                return
            }
            socket.send(text)
            outbox.removeFirst(seq: item.seq)
        }
    }

    private func sendNextChunk() {
        guard var current = chunk else { return }
        let piece = current.pieces[current.next]
        current.next += 1
        chunk = current
        sendNow("client:chunk", ["id": current.id, "data": piece, "last": current.next == current.pieces.count])
        let sent = current.next
        schedule(Self.chunkAckTimeout) { [weak self] in
            guard let self, let chunk = self.chunk, chunk.id == current.id, chunk.next == sent else { return }
            // The desktop never acked: give this message up and go on.
            self.finishChunk()
        }
    }

    private func chunkAcked(_ id: String) {
        guard let current = chunk, current.id == id else { return }
        if current.next < current.pieces.count {
            sendNextChunk()
        } else {
            finishChunk()
        }
    }

    private func finishChunk() {
        guard let current = chunk else { return }
        chunk = nil
        outbox.removeFirst(seq: current.seq)
        pump()
    }

    /// [text] in pieces of at most [maxBytes] UTF-8 bytes, never splitting a character's bytes.
    static func split(_ text: String, maxBytes: Int) -> [String] {
        let bytes = Array(text.utf8)
        var pieces: [String] = []
        var start = 0
        while start < bytes.count {
            var end = min(start + maxBytes, bytes.count)
            while end < bytes.count, end > start + 1, bytes[end] & 0xC0 == 0x80 { end -= 1 }
            pieces.append(String(decoding: bytes[start..<end], as: UTF8.self))
            start = end
        }
        return pieces
    }

    /// [text] with credential headers masked, for an untrusted session.
    static func masked(type: String, text: String) -> String {
        let paths: [[String]]
        switch type {
        case "client:network:request_start", "client:network:request_complete":
            paths = [["requestHeaders"], ["responseHeaders"]]
        case "client:breakpoint:hit":
            paths = [["request", "headers"], ["response", "headers"]]
        default:
            return text
        }
        guard var message = decodeJSON(text), var payload = message["payload"] as? [String: Any] else { return text }
        for path in paths { payload = maskHeaders(in: payload, at: path[...]) }
        message["payload"] = payload
        return encodeJSON(message) ?? text
    }

    private static func maskHeaders(in object: [String: Any], at path: ArraySlice<String>) -> [String: Any] {
        guard let key = path.first, let child = object[key] as? [String: Any] else { return object }
        var copy = object
        if path.count > 1 {
            copy[key] = maskHeaders(in: child, at: path.dropFirst())
        } else {
            copy[key] = maskHeaders(child)
        }
        return copy
    }

    static func maskHeaders(_ headers: [String: Any]) -> [String: Any] {
        var masked = headers
        for name in headers.keys where sensitiveHeaders.contains(name.lowercased()) {
            masked[name] = "[REDACTED]"
        }
        return masked
    }

    private static func positiveInt(_ value: Any?) -> Int? {
        guard let number = value as? NSNumber, number.intValue > 0 else { return nil }
        return number.intValue
    }
}
