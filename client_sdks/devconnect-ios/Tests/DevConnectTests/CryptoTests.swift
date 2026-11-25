@testable import DevConnect
import XCTest

final class CryptoTests: XCTestCase {
    func testProtocolVectors() {
        XCTAssertEqual(
            Crypto.hmacSHA256Hex(
                key: "K7QM-2PXA",
                message: "3f9a1c0d5e7b2a4c6d8e0f1a2b3c4d5e:6b1f0c2e-9a4d-4e7b-8c3a-2d1e0f9b8a7c"
            ),
            "290e84307398c1ded20cbc494b73574a9d3cf8f7216530bdd26c7baff0b0b0a0"
        )
        XCTAssertEqual(
            Crypto.hmacSHA256Hex(key: "123456", message: "abc:def"),
            "12e8879bca7a402f43d44f46ade0d9a75becd52cc87c786dcec2dd131e6e6994"
        )
        XCTAssertEqual(
            Crypto.sha256Hex("abc"),
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        )
    }

    func testNonceIsFresh32LowercaseHex() {
        let nonce = Crypto.nonce()
        XCTAssertNotNil(nonce.range(of: "^[0-9a-f]{32}$", options: .regularExpression))
        XCTAssertNotEqual(nonce, Crypto.nonce())
    }

    func testConstantTimeEqual() {
        XCTAssertTrue(Crypto.constantTimeEqual("abc", "abc"))
        XCTAssertFalse(Crypto.constantTimeEqual("abc", "abd"))
        XCTAssertFalse(Crypto.constantTimeEqual("abc", "abcd"))
    }
}
