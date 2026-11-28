package com.devconnect.core

import com.devconnect.TestDevConnect
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import java.io.File
import java.nio.file.Files

/**
 * A crash used to be queued for an async send and then the process died
 * with it. Now it's written to a file while it happens and sent as
 * `client:crash` once a desktop is connected.
 */
class CrashStoreTest {

    private lateinit var dir: File

    @Before
    fun setUp() {
        dir = Files.createTempDirectory("crashes").toFile()
        CrashStore.init(dir)
        TestDevConnect.enable()
    }

    @After
    fun tearDown() {
        TestDevConnect.disable()
        dir.deleteRecursively()
    }

    @Test
    fun `an uncaught exception survives the process and is sent once, at its crash time`() {
        val file = CrashStore.writeException(Thread.currentThread(), IllegalStateException("boom"))!!

        CrashStore.sendPending()

        val crash = TestDevConnect.messages("client:crash").single()
        val payload = crash.getJSONObject("payload")
        assertEquals("java.lang.IllegalStateException: boom", payload.getString("message"))
        assertEquals("fatal", payload.getString("severity"))
        assertTrue(payload.getString("stackTrace").contains("CrashStoreTest"))
        assertEquals(false, payload.getJSONObject("metadata").getBoolean("isNativeCrash"))
        assertEquals(payload.getJSONObject("metadata").getLong("crashedAt"), crash.getLong("timestamp"))
        assertFalse(file.exists())

        CrashStore.sendPending()
        assertEquals(1, TestDevConnect.messages("client:crash").size)
    }

    @Test
    fun `a native record from the last run is placed with its memory map`() {
        File(dir, "native.crash").writeText(
            """
            signal=11
            code=1
            addr=0x0
            pc=0x7b00001234
            pc=0x7c00000010
            maps
            7b00000000-7b00100000 r-xp 00002000 fd:00 42   /data/app/com.example/lib/arm64/libgame.so
            7b00100000-7b00200000 rw-p 00000000 00:00 0
            """.trimIndent()
        )

        CrashStore.init(dir) // the next launch
        CrashStore.sendPending()

        val payload = TestDevConnect.payloads("client:crash").single()
        assertEquals("Fatal signal SIGSEGV (11)", payload.getString("message"))
        assertEquals("native.crash", payload.getString("source"))
        assertEquals(
            "#00 pc 0000000000003234  /data/app/com.example/lib/arm64/libgame.so\n#01 pc 0000007c00000010",
            payload.getString("stackTrace"),
        )
        assertEquals(true, payload.getJSONObject("metadata").getBoolean("isNativeCrash"))
        assertTrue(dir.listFiles().orEmpty().isEmpty())
    }

    /** Libraries stored uncompressed are mapped from base.apk itself: frames named the APK, not the library. */
    @Test
    fun `a library mapped from inside the APK is named, with the pc in that library`() {
        val apkDir = Files.createTempDirectory("app").toFile()
        val apk = File(apkDir, "base.apk")
        val library = ByteArray(0x3000).also { "\u007fELF-libgame".toByteArray().copyInto(it) }
        java.util.zip.ZipOutputStream(apk.outputStream()).use { zip ->
            zip.putNextEntry(java.util.zip.ZipEntry("AndroidManifest.xml"))
            zip.write(ByteArray(500) { 7 })
            zip.closeEntry()
            zip.putNextEntry(java.util.zip.ZipEntry("lib/arm64-v8a/libgame.so").apply {
                method = java.util.zip.ZipEntry.STORED
                size = library.size.toLong()
                crc = java.util.zip.CRC32().apply { update(library) }.value
            })
            zip.write(library)
            zip.closeEntry()
        }
        val libraryStart = String(apk.readBytes(), Charsets.ISO_8859_1).indexOf("\u007fELF-libgame")
        File(dir, "native.crash").writeText(
            """
            signal=6
            pc=${"0x%x".format(0x7b00000000L + libraryStart + 0x1234)}
            maps
            7b00000000-7b00100000 r-xp 00000000 fd:00 42   ${apk.path}
            """.trimIndent()
        )

        CrashStore.init(dir)
        CrashStore.sendPending()

        assertEquals(
            "#00 pc 0000000000001234  ${apk.path}!lib/arm64-v8a/libgame.so",
            TestDevConnect.payloads("client:crash").single().getString("stackTrace"),
        )
        apkDir.deleteRecursively()
    }

    @Test
    fun `an unreadable record is dropped`() {
        File(dir, "pending-1-x.crash").writeText("not json")
        File(dir, "pending-2-y.native").writeText("garbage")

        CrashStore.sendPending()

        assertTrue(TestDevConnect.messages("client:crash").isEmpty())
        assertTrue(dir.listFiles().orEmpty().isEmpty())
    }
}
