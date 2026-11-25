import Foundation

/// Messages waiting for the desktop, oldest first. Past [maxCount] messages or
/// [maxBytes] of JSON the oldest are dropped.
struct Outbox {
    struct Item {
        let seq: Int
        let type: String
        let text: String
        let bytes: Int

        init(seq: Int, type: String, text: String) {
            self.seq = seq
            self.type = type
            self.text = text
            bytes = text.utf8.count
        }
    }

    let maxCount: Int
    let maxBytes: Int
    private(set) var items: [Item] = []
    private(set) var bytes = 0
    private var nextSeq = 0

    init(maxCount: Int = 1000, maxBytes: Int = 5 * 1024 * 1024) {
        self.maxCount = maxCount
        self.maxBytes = maxBytes
    }

    var first: Item? { items.first }

    mutating func append(type: String, text: String) {
        let item = Item(seq: nextSeq, type: type, text: text)
        nextSeq += 1
        items.append(item)
        bytes += item.bytes
        while !items.isEmpty, items.count > maxCount || bytes > maxBytes {
            bytes -= items.removeFirst().bytes
        }
    }

    /// Drops the oldest message, if it is still message [seq].
    mutating func removeFirst(seq: Int) {
        guard let head = items.first, head.seq == seq else { return }
        bytes -= items.removeFirst().bytes
    }
}
