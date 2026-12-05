import Foundation

/// Sends what the app writes to stdout (`print`) and stderr (`NSLog`) to the
/// desktop's Console, line by line, while still writing it to the original
/// streams: each fd is pointed at a pipe whose reader copies the bytes back.
enum StdioCapture {
    private struct Redirect {
        let fd: Int32
        let original: Int32
        let source: DispatchSourceRead
    }

    private static let lock = NSLock()
    private static var redirects: [Redirect] = []
    private static let queue = DispatchQueue(label: "com.devconnect.stdio")

    static func start() {
        lock.lock()
        defer { lock.unlock() }
        guard redirects.isEmpty else { return }
        // Line-buffered, so print() shows up line by line rather than per 4 KB.
        fflush(stdout)
        setvbuf(stdout, nil, _IOLBF, 0)
        for (fd, level, tag) in [(STDOUT_FILENO, "info", "stdout"), (STDERR_FILENO, "warn", "stderr")] {
            if let redirect = redirect(fd, level: level, tag: tag) { redirects.append(redirect) }
        }
    }

    static func stop() {
        lock.lock()
        defer { lock.unlock() }
        fflush(stdout)
        for redirect in redirects {
            dup2(redirect.original, redirect.fd)
            close(redirect.original)
            redirect.source.cancel()
        }
        redirects = []
    }

    private static func redirect(_ fd: Int32, level: String, tag: String) -> Redirect? {
        var ends: [Int32] = [0, 0]
        let original = dup(fd)
        guard original >= 0 else { return nil }
        guard pipe(&ends) == 0 else {
            close(original)
            return nil
        }
        let (reader, writer) = (ends[0], ends[1])
        dup2(writer, fd)
        close(writer)
        var pending: [UInt8] = []
        let source = DispatchSource.makeReadSource(fileDescriptor: reader, queue: queue)
        source.setEventHandler {
            var buffer = [UInt8](repeating: 0, count: 16 * 1024)
            let count = read(reader, &buffer, buffer.count)
            guard count > 0 else { return }
            _ = buffer.withUnsafeBytes { write(original, $0.baseAddress, count) }
            pending += buffer[0..<count]
            while let newline = pending.firstIndex(of: 10) {
                send(Array(pending[..<newline]), level: level, tag: tag)
                pending.removeSubrange(...newline)
            }
            // A runaway line without a newline goes out as it is.
            if pending.count > 64 * 1024 {
                send(pending, level: level, tag: tag)
                pending = []
            }
        }
        source.setCancelHandler { close(reader) }
        source.resume()
        return Redirect(fd: fd, original: original, source: source)
    }

    private static func send(_ bytes: [UInt8], level: String, tag: String) {
        let line = String(decoding: bytes, as: UTF8.self)
        guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        Core.shared?.send("client:log", ["level": level, "message": line, "tag": tag])
    }
}
