package com.devconnect.plugins

import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.runtime.snapshots.ObserverHandle
import com.devconnect.DevConnect
import java.lang.reflect.Method
import java.util.Collections
import java.util.Optional
import java.util.WeakHashMap
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Observes Compose `MutableState<T>` writes via the public
 * `Snapshot.registerApplyObserver` API (stable since Compose 1.0) and
 * reports them as `client:state:change` events.
 *
 * Opt-in: call `DevConnect.startComposeStateObserver(context)`. The apply
 * observer only notes which states changed; at most every 250 ms a
 * background thread reads each one's latest value and reports it if it
 * changed, so an infinite animation costs a few events a second, not one
 * per frame, and nothing is serialized on the main thread.
 *
 * Trade-offs vs ideal Compose instrumentation:
 *  - No variable names: a state is labelled by its value's type and its
 *    identity (`Compose::String@1a2b3c`).
 *  - We do NOT walk the slot table — that requires private APIs.
 *  - State values larger than 4 KB are truncated.
 *
 * Lifecycle: [start] is idempotent and installs an apply observer.
 * [stop] unregisters it.
 */
object ComposeStateObserver {

    private val running = AtomicBoolean(false)
    private var observerHandle: ObserverHandle? = null

    /**
     * Track the last emitted value per state instance so we only emit
     * when the value actually changes (not on every apply tick).
     */
    private val lastValues: MutableMap<Any, String> = Collections.synchronizedMap(WeakHashMap())

    /** States written since the last flush; weak, so a state the app drops isn't kept. */
    private val dirty: MutableMap<Any, Boolean> = Collections.synchronizedMap(WeakHashMap())

    /** Each state's label, fixed the first time it's reported. */
    private val labels: MutableMap<Any, String> = Collections.synchronizedMap(WeakHashMap())

    private val flushScheduled = AtomicBoolean(false)
    private val flusher by lazy {
        Executors.newSingleThreadScheduledExecutor { Thread(it, "DevConnect-compose-state").apply { isDaemon = true } }
    }

    /**
     * Cache of resolved `getValue()` [Method] per state class. `cls.methods`
     * is array-cloned on every call; on hot paths the same `MutableState`
     * subclass can show up thousands of times per second.
     *
     * `ConcurrentHashMap` rejects null values, so we wrap the lookup
     * result in `Optional` to record negative hits (no `getValue()`
     * method) without losing them on the next call.
     *
     * ponytail: per-class lookup table; bounded by the number of distinct
     * Compose state implementations in the host app. Replace with a
     * WeakReference cache if memory churn from dead classes becomes
     * measurable.
     */
    private val getValueMethodCache = ConcurrentHashMap<Class<*>, Optional<Method>>()

    /**
     * Cap on serialized value size in bytes (per spec: 4 KB).
     */
    private const val MAX_VALUE_BYTES = 4096
    private const val MAX_DESCRIBED_ITEMS = 100
    private const val COALESCE_MS = 250L

    fun isRunning(): Boolean = running.get()

    fun start(@Suppress("UNUSED_PARAMETER") context: Any? = null) {
        if (!DevConnect.isActive || !running.compareAndSet(false, true)) return
        try {
            observerHandle = Snapshot.registerApplyObserver { changedStates, _ ->
                // On the thread that applied the snapshot, usually the main one: just note the states.
                try {
                    for (state in changedStates) dirty[state] = true
                    if (flushScheduled.compareAndSet(false, true)) {
                        flusher.schedule(::flush, COALESCE_MS, TimeUnit.MILLISECONDS)
                    }
                } catch (_: Throwable) {
                    // observer must never throw
                }
            }
        } catch (_: Throwable) {
            // Snapshot API not available (running on the JVM unit-test runtime)
            // — gracefully no-op.
            observerHandle = null
            running.set(false)
        }
    }

    /** The latest value of each state written since the last flush, reported when it changed. */
    private fun flush() {
        flushScheduled.set(false)
        val states = synchronized(dirty) { dirty.keys.toList().also { dirty.clear() } }
        for (state in states) {
            try {
                val raw = safeStringify(state) ?: continue
                val truncated = raw.take(MAX_VALUE_BYTES)
                val prev = lastValues.put(state, truncated)
                if (prev == truncated) continue
                DevConnect.reportStateChange(
                    stateManager = "Compose::${labelOf(state)}",
                    action = "set",
                    previousState = if (prev != null) mapOf("value" to prev) else null,
                    nextState = mapOf("value" to truncated),
                )
            } catch (_: Throwable) {
                // one bad state must not stop the others
            }
        }
    }

    private fun labelOf(state: Any): String = synchronized(labels) {
        labels.getOrPut(state) {
            val valueType = runCatching { getValueMethod(state.javaClass)?.invoke(state)?.javaClass?.simpleName }
                .getOrNull()?.ifEmpty { null } ?: "State"
            "$valueType@${Integer.toHexString(System.identityHashCode(state))}"
        }
    }

    fun stop() {
        // Always clear the per-class method cache, even if we never
        // observed. The JVM unit-test runtime can't construct a
        // Snapshot observer (and would set `running` back to false on
        // failure), so consumers may legitimately call stop() while
        // running is false; the cache still needs to be flushed.
        val wasRunning = running.compareAndSet(true, false)
        if (wasRunning) {
            val handle = observerHandle
            observerHandle = null
            if (handle != null) {
                try {
                    handle.dispose()
                } catch (_: Throwable) {}
            }
        }
        lastValues.clear()
        dirty.clear()
        labels.clear()
        getValueMethodCache.clear()
    }

    /**
     * Try to get a string representation of a Compose `State<T>` value
     * without forcing evaluation if it's already invalid.
     */
    private fun safeStringify(state: Any): String? {
        // State<T> exposes `getValue()` via property delegate. Use reflection
        // because we don't import compose.runtime.State to keep this file
        // minimal — the consumer's app module already pulls in Compose.
        return try {
            val getValueMethod = getValueMethod(state.javaClass) ?: return null
            val value = getValueMethod.invoke(state)
            value?.let { describe(it) }
        } catch (_: Throwable) {
            null
        }
    }

    /**
     * The no-arg `getValue()` of [cls], looked up once: `Optional` stores
     * both a found method and a miss, which ConcurrentHashMap can't as null.
     */
    private fun getValueMethod(cls: Class<*>): Method? = getValueMethodCache
        .getOrPut(cls) { Optional.ofNullable(cls.methods.firstOrNull { it.name == "getValue" && it.parameterCount == 0 }) }
        .orElse(null)

    /** Big collections and maps, and arrays, as [preview]; anything else as its toString(). */
    private fun describe(value: Any): String = when {
        value is Collection<*> && value.size > MAX_DESCRIBED_ITEMS -> preview(value, value.size)
        value is Map<*, *> && value.size > MAX_DESCRIBED_ITEMS -> preview(value.entries, value.size)
        value.javaClass.isArray -> {
            val size = java.lang.reflect.Array.getLength(value)
            preview(List(minOf(size, MAX_DESCRIBED_ITEMS)) { java.lang.reflect.Array.get(value, it) }, size)
        }
        else -> value.toString()
    }

    /** "[a, b, … N items]": the first MAX_DESCRIBED_ITEMS of [items], then their [size] if some are left out. */
    private fun preview(items: Iterable<*>, size: Int): String = items.take(MAX_DESCRIBED_ITEMS)
        .joinToString(prefix = "[", postfix = if (size > MAX_DESCRIBED_ITEMS) ", … $size items]" else "]")
}