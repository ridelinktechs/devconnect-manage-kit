import Foundation

/// A request or response body as the desktop gets it: text itself up to the
/// cap (cut past it), binary up to 1 MB as a `data:` URL, else `"<N bytes>"`.
struct CapturedBody {
    static let maxBinaryBytes = 1_048_576
    private static let textTypeHints = ["text/", "json", "xml", "javascript", "x-www-form-urlencoded", "graphql"]

    /// The body to send (a string), nil when there is none.
    let value: String?
    /// The text was cut to the cap.
    let truncated: Bool
    /// [value] is exactly the original bytes, so the desktop can send it again.
    let replayable: Bool

    /// [prefix] holds the body's first bytes (all of them when it fits the caps);
    /// [totalBytes] is its whole length.
    init(prefix: Data, totalBytes: Int, contentType: String?, maxTextBytes: Int) {
        guard totalBytes > 0 else {
            value = nil
            truncated = false
            replayable = true
            return
        }
        let type = contentType?.lowercased() ?? ""
        if Self.isText(type: type, sample: prefix) {
            let whole = totalBytes <= maxTextBytes && prefix.count == totalBytes
            let bytes = whole ? prefix : prefix.prefix(maxTextBytes)
            let exact = String(data: bytes, encoding: .utf8)
            value = exact ?? Self.decodeCut(bytes)
            truncated = !whole
            replayable = whole && exact != nil
        } else if totalBytes <= Self.maxBinaryBytes, prefix.count == totalBytes {
            let mime = type.split(separator: ";").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
            value = "data:\(mime.isEmpty ? "application/octet-stream" : mime);base64,\(prefix.base64EncodedString())"
            truncated = false
            replayable = false
        } else {
            value = "<\(totalBytes) bytes>"
            truncated = false
            replayable = false
        }
    }

    init(_ data: Data?, contentType: String?, maxTextBytes: Int) {
        let data = data ?? Data()
        self.init(prefix: data, totalBytes: data.count, contentType: contentType, maxTextBytes: maxTextBytes)
    }

    /// Text by content type; without one, bytes that decode as UTF-8.
    private static func isText(type: String, sample: Data) -> Bool {
        if !type.isEmpty { return textTypeHints.contains { type.contains($0) } }
        // A cap may cut a character: allow up to 3 dangling bytes.
        let head = sample.prefix(4096)
        return (0...min(3, head.count)).contains { String(data: head.dropLast($0), encoding: .utf8) != nil }
    }

    /// UTF-8 cut at an arbitrary byte: the dangling end of a character is dropped.
    private static func decodeCut(_ bytes: Data) -> String {
        for drop in 0...min(3, bytes.count) {
            if let text = String(data: bytes.dropLast(drop), encoding: .utf8) { return text }
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    /// How much of a streamed body to keep to build this: enough for either cap.
    static func keepBytes(maxTextBytes: Int) -> Int {
        max(maxTextBytes, maxBinaryBytes)
    }
}
