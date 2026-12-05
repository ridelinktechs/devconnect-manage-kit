package com.devconnect.core

import com.devconnect.DevConnect
import org.json.JSONObject
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.Inet4Address
import java.net.InetSocketAddress
import java.net.NetworkInterface
import java.net.Socket
import java.net.SocketTimeoutException
import java.util.UUID
import java.util.concurrent.Callable
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicReference

/** This device's stable id, plus finding the desktop on the network and caching its address. */
internal object HostDiscovery {
    private const val DESKTOP_APP = "DevConnect Manage Tool"

    /** UDP discovery port — the desktop broadcasts beacons here every 2 s. */
    private const val DISCOVERY_PORT = 41234

    /** This machine through adb reverse, and the emulators' aliases for the host. */
    private val LOCAL_CANDIDATES = listOf("10.0.2.2", "10.0.3.2", "127.0.0.1")

    private fun getPrefs(): android.content.SharedPreferences? {
        return DevConnect.appContext?.getSharedPreferences("dc_session", android.content.Context.MODE_PRIVATE)
    }

    /**
     * ANDROID_ID + package, so it survives reinstalls of the same build;
     * [processName] is added for a secondary process, which would otherwise
     * claim the main process's device.
     */
    @android.annotation.SuppressLint("HardwareIds")
    fun generateStableDeviceId(appName: String, processName: String? = null): String {
        // deviceId is only derived from appContext — calling [init] without
        // a Context is now a programmer error (was previously a silent
        // privacy leak via Build.FINGERPRINT).
        val ctx = DevConnect.appContext
            ?: throw IllegalStateException(
                "DevConnect.init must be called with a Context before deviceId is used"
            )
        val androidId = android.provider.Settings.Secure.getString(
            ctx.contentResolver,
            android.provider.Settings.Secure.ANDROID_ID
        ) ?: ""
        val seed = "$androidId:${ctx.packageName}" + (processName?.let { ":$it" } ?: "")
        return UUID.nameUUIDFromBytes(seed.toByteArray()).toString()
    }

    /** Cached host + server's stable machineId for identity verification. */
    private data class CachedHost(val host: String, val machineId: String)

    /**
     * Cache the discovered host. Stored as plain JSON in `dc_session`
     * SharedPreferences (MODE_PRIVATE): dev-only connection metadata (IP +
     * machineId).
     */
    fun saveHostCache(host: String, port: Int, machineId: String?) {
        try {
            val plain = JSONObject().apply {
                put("h", host)
                put("p", port)
                put("t", System.currentTimeMillis())
                if (machineId != null) put("m", machineId)
            }.toString()
            getPrefs()?.edit()?.putString("dc_s", plain)?.apply()
        } catch (_: Exception) {}
    }

    /** Invalidate the cached host. Used when verification fails. */
    private fun clearHostCache() {
        try {
            getPrefs()?.edit()?.remove("dc_s")?.apply()
        } catch (_: Exception) {}
    }

    private fun readHostCache(port: Int): CachedHost? {
        try {
            val plain = getPrefs()?.getString("dc_s", null) ?: return null
            val json = JSONObject(plain)
            val cachedTime = json.optLong("t", 0)
            if (System.currentTimeMillis() - cachedTime > 24 * 60 * 60 * 1000) return null
            if (json.optInt("p") != port) return null
            val host = json.optString("h").ifEmpty { return null }
            // A cache without machineId can't be verified: treat it as absent.
            val machineId = json.optString("m").ifEmpty { return null }
            return CachedHost(host, machineId)
        } catch (_: Exception) {}
        return null
    }

    /**
     * The machineId of the DevConnect desktop answering `GET http://host:port/`
     * (`""` if it gives none), or null when nothing, or something else,
     * answers. A plain socket, so the app's cleartext policy doesn't apply.
     */
    fun identify(host: String, port: Int, timeoutMs: Int): String? = try {
        Socket().use { socket ->
            socket.connect(InetSocketAddress(host, port), timeoutMs)
            socket.soTimeout = maxOf(timeoutMs, 1000)
            socket.getOutputStream().apply {
                // HTTP/1.0: the desktop answers with a plain body and closes.
                write("GET / HTTP/1.0\r\nHost: $host:$port\r\n\r\n".toByteArray())
                flush()
            }
            val response = java.io.ByteArrayOutputStream()
            val buffer = ByteArray(4096)
            val input = socket.getInputStream()
            while (response.size() < 64 * 1024) {
                val n = input.read(buffer)
                if (n == -1) break
                response.write(buffer, 0, n)
            }
            val text = response.toString("UTF-8")
            val body = text.substring(text.indexOf('{'), text.lastIndexOf('}') + 1)
            val json = JSONObject(body)
            if (json.optString("app") == DESKTOP_APP) json.optString("machineId") else null
        }
    } catch (_: Exception) {
        null
    }

    /**
     * Finds the desktop, skipping the `host|machineId` pairs in [rejected].
     * A [full] search tries the cached host (if it still answers with the
     * same machineId), then this machine / the emulator's host racing the
     * UDP beacon (a beacon from the cached machineId wins), then, in the
     * foreground, the device's own /24. Otherwise only the local candidates.
     */
    fun find(port: Int, rejected: Set<String>, full: Boolean): String? {
        fun accepted(host: String, machineId: String?) = machineId != null && "$host|$machineId" !in rejected

        val cached = if (full) readHostCache(port) else null
        if (cached != null) {
            val id = identify(cached.host, port, 1500)
            if (id == cached.machineId && accepted(cached.host, id)) return cached.host
            clearHostCache()
        }

        val pool = Executors.newFixedThreadPool(LOCAL_CANDIDATES.size + 1)
        try {
            val local = LOCAL_CANDIDATES.map { host ->
                pool.submit(Callable { host.takeIf { accepted(it, identify(it, port, 300)) } })
            }
            val beacon = if (full) pool.submit(Callable { listenForBeacon(port, cached?.machineId, rejected) }) else null
            for (candidate in local) {
                runCatching { candidate.get(2, TimeUnit.SECONDS) }.getOrNull()?.let { return it }
            }
            beacon?.let { runCatching { it.get(4, TimeUnit.SECONDS) }.getOrNull() }?.let { return it }
        } finally {
            pool.shutdownNow()
        }

        return if (full && isForeground()) scanSubnet(port, rejected) else null
    }

    /**
     * Listens for the desktop's beacon (`{"type":"devconnect_beacon","port":9090,
     * "machineId":…}`, every 2 s) for up to 2.5 s: one from [machineId] wins
     * at once, else the first one heard.
     */
    private fun listenForBeacon(port: Int, machineId: String?, rejected: Set<String>): String? {
        val socket = try {
            DatagramSocket(null).apply {
                reuseAddress = true
                bind(InetSocketAddress(DISCOVERY_PORT))
            }
        } catch (_: Exception) {
            return null
        }
        socket.use {
            val deadline = System.currentTimeMillis() + 2500
            var first: String? = null
            val buffer = ByteArray(2048)
            while (true) {
                val left = deadline - System.currentTimeMillis()
                if (left <= 0) return first
                it.soTimeout = left.toInt()
                val packet = DatagramPacket(buffer, buffer.size)
                try {
                    it.receive(packet)
                } catch (_: SocketTimeoutException) {
                    return first
                } catch (_: Exception) {
                    return first
                }
                val json = runCatching { JSONObject(String(packet.data, 0, packet.length)) }.getOrNull() ?: continue
                if (json.optString("type") != "devconnect_beacon" || json.optInt("port") != port) continue
                val host = packet.address?.hostAddress ?: continue
                val id = json.optString("machineId")
                if ("$host|$id" in rejected) continue
                if (machineId == null || id == machineId) return host
                if (first == null) first = host
            }
        }
    }

    /**
     * Probes .1–.254 of this device's Wi-Fi/Ethernet /24, 32 at a time with
     * a 300 ms connect timeout; the first host answering as DevConnect wins.
     */
    private fun scanSubnet(port: Int, rejected: Set<String>): String? {
        val own = localIPv4() ?: return null
        val prefix = own.substringBeforeLast('.')
        val found = AtomicReference<String?>()
        val pool = Executors.newFixedThreadPool(32)
        try {
            val probes = (1..254).map { "$prefix.$it" }.filter { it != own }.map { host ->
                pool.submit {
                    if (found.get() != null) return@submit
                    val id = identify(host, port, 300)
                    if (id != null && "$host|$id" !in rejected) found.compareAndSet(null, host)
                }
            }
            for (probe in probes) {
                if (found.get() != null) break
                runCatching { probe.get() }
            }
        } finally {
            pool.shutdownNow()
        }
        return found.get()
    }

    /** This device's IPv4 address on Wi-Fi or Ethernet (not cellular, VPN or loopback). */
    private fun localIPv4(): String? = try {
        NetworkInterface.getNetworkInterfaces().toList()
            .filter { it.isUp && !it.isLoopback && WIFI_OR_ETHERNET.any(it.name::startsWith) }
            .sortedBy { if (it.name.startsWith("wlan")) 0 else 1 }
            .flatMap { it.inetAddresses.toList() }
            .firstOrNull { it is Inet4Address && !it.isLoopbackAddress }
            ?.hostAddress
    } catch (_: Exception) {
        null
    }

    private val WIFI_OR_ETHERNET = listOf("wlan", "eth", "en")

    /** The platform says the app is in the foreground (or can't say): subnet scans run only then. */
    private fun isForeground(): Boolean = try {
        val state = android.app.ActivityManager.RunningAppProcessInfo()
        android.app.ActivityManager.getMyMemoryState(state)
        state.importance <= android.app.ActivityManager.RunningAppProcessInfo.IMPORTANCE_VISIBLE
    } catch (_: Throwable) {
        true
    }
}
