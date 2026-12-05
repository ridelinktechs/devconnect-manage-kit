package com.devconnect.client

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** Protocol v2 §1 test vectors: every SDK and the desktop must agree on these. */
class CryptoTest {

    @Test
    fun `hmac and sha256 match the protocol vectors`() {
        assertEquals(
            "290e84307398c1ded20cbc494b73574a9d3cf8f7216530bdd26c7baff0b0b0a0",
            Crypto.hmacSha256Hex("K7QM-2PXA", "3f9a1c0d5e7b2a4c6d8e0f1a2b3c4d5e:6b1f0c2e-9a4d-4e7b-8c3a-2d1e0f9b8a7c"),
        )
        assertEquals(
            "12e8879bca7a402f43d44f46ade0d9a75becd52cc87c786dcec2dd131e6e6994",
            Crypto.hmacSha256Hex("123456", "abc:def"),
        )
        assertEquals("ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", Crypto.sha256Hex("abc"))
    }

    @Test
    fun `a nonce is 32 lowercase hex characters, fresh each time`() {
        val nonce = Crypto.nonce()
        assertTrue(nonce, Regex("[0-9a-f]{32}").matches(nonce))
        assertNotEquals(nonce, Crypto.nonce())
    }

    @Test
    fun `constant-time equality`() {
        assertTrue(Crypto.constantTimeEquals("abc", "abc"))
        assertFalse(Crypto.constantTimeEquals("abc", "abd"))
        assertFalse(Crypto.constantTimeEquals("abc", "abcd"))
    }

    @Test
    fun `trust follows the host and the pairing code`() {
        for (host in listOf("localhost", "127.0.0.1", "::1", "[::1]", "10.0.2.2", "10.0.3.2")) {
            assertEquals(host, "loopback", WebSocketClient.trustFor(host, hasPairingCode = true))
        }
        assertEquals("pairing", WebSocketClient.trustFor("192.168.1.20", hasPairingCode = true))
        assertEquals("none", WebSocketClient.trustFor("192.168.1.20", hasPairingCode = false))
    }
}
