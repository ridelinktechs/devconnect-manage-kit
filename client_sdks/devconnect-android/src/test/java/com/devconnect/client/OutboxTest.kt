package com.devconnect.client

import org.junit.Assert.assertEquals
import org.junit.Test

/** The offline queue is bounded by bytes (5 MB) as well as by count (1000), dropping the oldest. */
class OutboxTest {

    @Test
    fun `past the byte budget the oldest messages go`() {
        val outbox = Outbox()
        repeat(12) { outbox.add(ByteArray(512 * 1024) { _ -> it.toByte() }) }

        assertEquals(10, outbox.size)
        assertEquals(5L * 1024 * 1024, outbox.bytes)
        assertEquals(2.toByte(), outbox.first()!!.data[0])
    }

    @Test
    fun `past the count the oldest messages go`() {
        val outbox = Outbox()
        repeat(1500) { outbox.add(byteArrayOf(it.toByte())) }

        assertEquals(1000, outbox.size)
        assertEquals(500.toByte(), outbox.first()!!.data[0])
    }

    @Test
    fun `one message bigger than the budget still waits, alone`() {
        val outbox = Outbox(maxBytes = 1024)
        outbox.add(ByteArray(10))
        outbox.add(ByteArray(4096))

        assertEquals(1, outbox.size)
        assertEquals(4096, outbox.first()!!.data.size)
    }

    @Test
    fun `removing the head only removes the message that was sent`() {
        val outbox = Outbox(maxCount = 2)
        outbox.add(byteArrayOf(1))
        val sent = outbox.first()!!.seq
        outbox.add(byteArrayOf(2))
        outbox.add(byteArrayOf(3)) // drops message 1 while it was being written

        outbox.removeFirst(sent)

        assertEquals(2, outbox.size)
        assertEquals(2.toByte(), outbox.first()!!.data[0])
    }
}
