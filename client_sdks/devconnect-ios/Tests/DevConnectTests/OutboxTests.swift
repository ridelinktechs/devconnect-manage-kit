@testable import DevConnect
import XCTest

final class OutboxTests: XCTestCase {
    func testDefaultsAreThousandMessagesAndFiveMegabytes() {
        let outbox = Outbox()
        XCTAssertEqual(outbox.maxCount, 1000)
        XCTAssertEqual(outbox.maxBytes, 5 * 1024 * 1024)
    }

    func testOldestGoFirstPastTheByteBudget() {
        var outbox = Outbox()
        let megabyte = String(repeating: "x", count: 1024 * 1024)
        for i in 0..<7 { outbox.append(type: "t\(i)", text: megabyte) }
        XCTAssertLessThanOrEqual(outbox.bytes, 5 * 1024 * 1024)
        XCTAssertEqual(outbox.items.map(\.type), ["t2", "t3", "t4", "t5", "t6"])
    }

    func testOldestGoFirstPastTheCount() {
        var outbox = Outbox(maxCount: 3, maxBytes: 1000)
        for i in 0..<5 { outbox.append(type: "t\(i)", text: "m") }
        XCTAssertEqual(outbox.items.map(\.type), ["t2", "t3", "t4"])
        XCTAssertEqual(outbox.bytes, 3)
    }

    func testRemoveFirstOnlyDropsTheMessageItNames() {
        var outbox = Outbox(maxCount: 10, maxBytes: 100)
        outbox.append(type: "a", text: "1")
        outbox.append(type: "b", text: "2")
        let second = outbox.items[1].seq
        outbox.removeFirst(seq: second)
        XCTAssertEqual(outbox.items.map(\.type), ["a", "b"])
        outbox.removeFirst(seq: outbox.items[0].seq)
        XCTAssertEqual(outbox.items.map(\.type), ["b"])
        XCTAssertEqual(outbox.bytes, 1)
    }
}
