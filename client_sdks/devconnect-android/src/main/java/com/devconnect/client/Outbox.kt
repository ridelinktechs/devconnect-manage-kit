package com.devconnect.client

/**
 * Messages waiting for the desktop, oldest first, as UTF-8. Past [maxCount]
 * messages or [maxBytes] the oldest are dropped (the newest always stays).
 * Not thread-safe: [WebSocketClient] guards it.
 */
internal class Outbox(private val maxCount: Int = 1000, private val maxBytes: Long = 5L * 1024 * 1024) {
    class Item(val seq: Long, val data: ByteArray)

    private val items = ArrayDeque<Item>()
    private var nextSeq = 0L

    var bytes = 0L
        private set
    val size: Int get() = items.size

    fun add(data: ByteArray) {
        items.addLast(Item(nextSeq++, data))
        bytes += data.size
        while (items.size > 1 && (items.size > maxCount || bytes > maxBytes)) {
            bytes -= items.removeFirst().data.size
        }
    }

    fun first(): Item? = items.firstOrNull()

    /** Drops the oldest message, if it is still message [seq]. */
    fun removeFirst(seq: Long) {
        val head = items.firstOrNull() ?: return
        if (head.seq != seq) return
        items.removeFirst()
        bytes -= head.data.size
    }
}
