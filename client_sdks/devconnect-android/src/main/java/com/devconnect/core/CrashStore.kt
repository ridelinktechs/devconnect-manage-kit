package com.devconnect.core

import com.devconnect.DevConnect
import org.json.JSONObject
import java.io.File
import java.util.UUID

/**
 * Crash records written while the app dies (an uncaught exception here, a
 * fatal signal in signal_handler.cpp) and sent as `client:crash` once a
 * desktop is connected: the dying process can't send them itself.
 */
internal object CrashStore {
    /** Where the native handler writes; set aside as a pending record at the next start. */
    private const val NATIVE_FILE = "native.crash"

    @Volatile private var directory: File? = null

    class Pending(val file: File, val time: Long, val payload: JSONObject)

    fun init(context: android.content.Context) = init(File(context.cacheDir, "devconnect/crashes"))

    /** Uses [dir] for records and sets the last run's native record aside for sending. */
    fun init(dir: File) {
        dir.mkdirs()
        directory = dir
        val native = File(dir, NATIVE_FILE)
        if (native.exists()) native.renameTo(File(dir, "pending-${native.lastModified()}-${UUID.randomUUID()}.native"))
    }

    /** The file the native handler writes a fatal signal to; null before [init]. */
    fun nativePath(): String? = directory?.let { File(it, NATIVE_FILE).path }

    /** Writes [throwable] as a pending record, synchronously: the process is about to die. */
    fun writeException(thread: Thread, throwable: Throwable): File? {
        val dir = directory ?: return null
        val now = System.currentTimeMillis()
        val payload = JSONObject()
            .put("platform", "android")
            .put("severity", "fatal")
            .put("message", "${throwable.javaClass.name}: ${throwable.message ?: ""}".trimEnd(' ', ':'))
            .put("stackTrace", throwable.stackTraceToString())
            .put("source", "uncaught_exception")
            .put("deviceInfo", deviceInfo())
            .put("metadata", JSONObject()
                .put("threadName", thread.name)
                .put("exceptionClass", throwable.javaClass.name)
                .put("isNativeCrash", false)
                .put("crashedAt", now))
        val file = File(dir, "pending-$now-${UUID.randomUUID()}.crash")
        file.writeText(payload.toString())
        return file
    }

    /** The records not sent yet, oldest first; unreadable ones are deleted. */
    fun pending(): List<Pending> {
        val files = directory?.listFiles { file -> file.name.startsWith("pending-") }.orEmpty().sortedBy { it.name }
        return files.mapNotNull { file ->
            val payload = try {
                if (file.name.endsWith(".native")) parseNative(file.readText(), file.lastModified())
                else JSONObject(file.readText())
            } catch (_: Exception) {
                null
            }
            if (payload == null) {
                file.delete()
                return@mapNotNull null
            }
            val time = payload.optJSONObject("metadata")?.optLong("crashedAt") ?: file.lastModified()
            Pending(file, time, payload)
        }
    }

    /** Sends every pending record as `client:crash`, stamped with its crash time, then deletes it. */
    fun sendPending() {
        for (record in pending()) {
            DevConnect.send("client:crash", record.payload, timestamp = record.time)
            record.file.delete()
        }
    }

    /**
     * A native record (`signal=`, `code=`, `addr=`, `pc=` lines, then `maps`
     * and a copy of /proc/self/maps) as a `client:crash` payload, each frame
     * as tombstones show it: `#00 pc <offset in the file>  <library>`.
     */
    fun parseNative(text: String, time: Long): JSONObject? {
        var signal = 0
        var code = 0
        var address: String? = null
        val pcs = mutableListOf<Long>()
        val lines = text.lineSequence().iterator()
        while (lines.hasNext()) {
            val line = lines.next()
            when {
                line == "maps" -> break
                line.startsWith("signal=") -> signal = line.substringAfter('=').toIntOrNull() ?: 0
                line.startsWith("code=") -> code = line.substringAfter('=').toIntOrNull() ?: 0
                line.startsWith("addr=") -> address = line.substringAfter('=')
                line.startsWith("pc=0x") -> parseHex(line.substringAfter("0x"))?.let(pcs::add)
            }
        }
        if (signal <= 0) return null
        val maps = lines.asSequence().mapNotNull(::parseMapping).toList()
        val stack = pcs.mapIndexed { i, pc ->
            val mapping = maps.firstOrNull { pc >= it.start && pc < it.end }
            val frame = "#%02d pc ".format(i)
            if (mapping == null) frame + "%016x".format(pc)
            else frame + "%016x  %s".format(pc - mapping.start + mapping.offset, mapping.path)
        }
        val name = SIGNAL_NAMES[signal] ?: "signal $signal"
        return JSONObject()
            .put("platform", "android")
            .put("severity", "crash")
            .put("message", "Fatal signal $name ($signal)")
            .put("stackTrace", stack.joinToString("\n"))
            .put("source", "native.crash")
            .put("deviceInfo", deviceInfo())
            .put("metadata", JSONObject()
                .put("signal", signal)
                .put("signalName", name)
                .put("code", code)
                .apply { address?.let { put("faultAddress", it) } }
                .put("isNativeCrash", true)
                .put("crashedAt", time))
    }

    private class Mapping(val start: Long, val end: Long, val offset: Long, val path: String)

    /** One /proc/self/maps line (`start-end perms offset dev inode path`); only file-backed ones help. */
    private fun parseMapping(line: String): Mapping? {
        val parts = line.trim().split(Regex("\\s+"), limit = 6)
        if (parts.size < 6 || !parts[5].startsWith("/")) return null
        val range = parts[0].split('-')
        return Mapping(
            start = parseHex(range.getOrNull(0)) ?: return null,
            end = parseHex(range.getOrNull(1)) ?: return null,
            offset = parseHex(parts[2]) ?: 0,
            path = parts[5],
        )
    }

    private fun parseHex(text: String?): Long? = text?.let { runCatching { java.lang.Long.parseUnsignedLong(it, 16) }.getOrNull() }

    private val SIGNAL_NAMES = mapOf(
        4 to "SIGILL", 5 to "SIGTRAP", 6 to "SIGABRT", 7 to "SIGBUS", 8 to "SIGFPE", 11 to "SIGSEGV", 31 to "SIGSYS",
    )

    fun deviceInfo(): String = try {
        "Android ${android.os.Build.VERSION.SDK_INT} | ${android.os.Build.MANUFACTURER} ${android.os.Build.MODEL}"
    } catch (_: Throwable) {
        "Android unknown"
    }
}
