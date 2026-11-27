package com.devconnect.plugins

import android.app.Activity
import android.app.Application
import android.os.Bundle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.ViewModelStore
import androidx.lifecycle.ViewModelStoreOwner
import com.devconnect.DevConnect
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch
import java.util.Collections
import java.util.WeakHashMap
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.reflect.KProperty1
import kotlin.reflect.full.memberProperties
import kotlin.reflect.jvm.isAccessible

/**
 * Walks the `ViewModelStore` of every resumed Activity (and, with
 * [Options.includeFragments], of its fragments), finds ViewModels whose
 * properties expose `StateFlow<*>` or `LiveData<*>`, and reports each new
 * value as a `client:state:change` event.
 *
 * Reflection-only — we never link against a specific ViewModel class, so
 * it works against any consumer ViewModel. Each ViewModel instance is
 * observed once (a screen opened again gets its new ViewModel observed);
 * its observers stop when it's cleared. The stores are read on the main
 * thread, the reflection runs off it, cached per class.
 *
 * Needs `androidx.lifecycle:lifecycle-viewmodel` (any AndroidX app has it);
 * without it [start] does nothing.
 *
 * Lifecycle: [start] is idempotent and installs an
 * `ActivityLifecycleCallbacks`. [stop] unregisters the callbacks and
 * cancels all observers.
 *
 * Static utility [discoverViewModel] is exposed for unit-testing and
 * for consumers who want to wire their own ViewModelStore scanning.
 */
object ViewModelAutoDiscoverer {

    data class Options(
        /** Include ViewModels from the Fragment scope as well (AndroidX fragments, read reflectively). */
        val includeFragments: Boolean = true,
    )

    private val running = AtomicBoolean(false)
    private var callbacks: Application.ActivityLifecycleCallbacks? = null
    private var app: Application? = null

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    /** The ViewModels being observed, by identity, held weakly; each one's observers run under its job. */
    private val observed: MutableMap<ViewModel, Job> = Collections.synchronizedMap(WeakHashMap())

    /** The StateFlow / LiveData properties of each ViewModel class, found once. */
    private val stateProperties = ConcurrentHashMap<Class<*>, List<Pair<KProperty1<Any, *>, String>>>()

    fun isRunning(): Boolean = running.get()

    /**
     * Walk one ViewModelStore and return a list of `(propertyName, typeLabel)`
     * for each property that looks like state-bearing, observing the
     * ViewModels not observed yet. Used by both the production lifecycle
     * hook (off the main thread) and by unit tests.
     */
    fun discoverViewModel(
        store: ViewModelStore,
        ownerLabel: String,
    ): List<Pair<String, String>> = viewModels(store).flatMap { vm ->
        val properties = propertiesOf(vm)
        attach(vm, ownerLabel, properties)
        properties.map { (property, kind) -> property.name to kind }
    }

    /** The store's ViewModels, from its private map (`map` since lifecycle 2.7, `mMap` before). */
    private fun viewModels(store: ViewModelStore): List<ViewModel> {
        val field = mapField ?: return emptyList()
        return try {
            (field.get(store) as? Map<*, *>)?.values?.filterIsInstance<ViewModel>().orEmpty()
        } catch (_: Exception) {
            emptyList()
        }
    }

    private val mapField by lazy {
        listOf("map", "mMap").firstNotNullOfOrNull { name ->
            runCatching { ViewModelStore::class.java.getDeclaredField(name).apply { isAccessible = true } }.getOrNull()
        }
    }

    @Suppress("UNCHECKED_CAST")
    private fun propertiesOf(vm: ViewModel): List<Pair<KProperty1<Any, *>, String>> =
        stateProperties.getOrPut(vm.javaClass) {
            try {
                vm::class.memberProperties.mapNotNull { property ->
                    val typeName = property.returnType.toString()
                    val kind = when {
                        typeName.contains("StateFlow") -> "StateFlow"
                        typeName.contains("LiveData") -> "LiveData"
                        else -> return@mapNotNull null
                    }
                    (property as KProperty1<Any, *>) to kind
                }
            } catch (_: Throwable) {
                emptyList() // a class kotlin-reflect can't read
            }
        }

    private fun attach(vm: ViewModel, ownerLabel: String, properties: List<Pair<KProperty1<Any, *>, String>>) {
        if (properties.isEmpty()) return
        val job = synchronized(observed) {
            if (observed.containsKey(vm)) return
            SupervisorJob().also { observed[vm] = it }
        }
        // Observers end with the ViewModel (lifecycle 2.5+; older ones keep them for the process).
        runCatching { vm.addCloseable(AutoCloseable { job.cancel() }) }
        val stateManager = "$ownerLabel::${vm.javaClass.simpleName}"
        for ((property, _) in properties) {
            val holder = try {
                property.isAccessible = true
                property.get(vm)
            } catch (_: Throwable) {
                null
            } ?: continue
            when (holder) {
                is StateFlow<*> -> CoroutineScope(scope.coroutineContext + job).launch {
                    val change = Change(stateManager, property.name)
                    holder.collect { change.report(it) }
                }
                is androidx.lifecycle.LiveData<*> -> observeLiveData(holder, Change(stateManager, property.name), job)
            }
        }
    }

    /** `observeForever` must run on the main thread; the observer goes with [job]. */
    private fun observeLiveData(liveData: androidx.lifecycle.LiveData<*>, change: Change, job: Job) {
        val observer = androidx.lifecycle.Observer<Any?> { change.report(it) }
        onMain {
            @Suppress("UNCHECKED_CAST")
            (liveData as androidx.lifecycle.LiveData<Any?>).observeForever(observer)
            job.invokeOnCompletion { onMain { liveData.removeObserver(observer) } }
        }
    }

    /** One property's last value, null included, so only a change is reported. */
    private class Change(private val stateManager: String, private val property: String) {
        private var seen = false
        private var last: Any? = null

        @Synchronized
        fun report(value: Any?) {
            if (seen && last == value) return
            val previous = if (seen) mapOf(property to last) else null
            seen = true
            last = value
            DevConnect.reportStateChange(
                stateManager = stateManager,
                action = "set",
                previousState = previous,
                nextState = mapOf(property to value),
            )
        }
    }

    fun start(context: Any? = null, opts: Options = Options()) {
        if (!DevConnect.isActive || !running.compareAndSet(false, true)) return
        val a = (context as? Application)
            ?: (context as? android.content.Context)?.applicationContext as? Application
        if (a == null || !lifecycleViewModelAvailable()) {
            running.set(false)
            return
        }
        app = a

        val c = object : Application.ActivityLifecycleCallbacks {
            override fun onActivityCreated(activity: Activity, savedInstanceState: Bundle?) {}
            override fun onActivityStarted(activity: Activity) {}
            override fun onActivityResumed(activity: Activity) {
                // Stores are read here, on the main thread; the reflection runs off it.
                val stores = owners(activity, opts.includeFragments).mapNotNull { (label, owner) ->
                    runCatching { label to owner.viewModelStore }.getOrNull() // a detached fragment throws
                }
                val viewModels = stores.map { (label, store) -> label to viewModels(store) }
                scope.launch {
                    for ((label, list) in viewModels) {
                        for (vm in list) attach(vm, label, propertiesOf(vm))
                    }
                }
            }
            override fun onActivityPaused(activity: Activity) {}
            override fun onActivityStopped(activity: Activity) {}
            override fun onActivitySaveInstanceState(activity: Activity, outState: Bundle) {}
            override fun onActivityDestroyed(activity: Activity) {}
        }
        callbacks = c
        a.registerActivityLifecycleCallbacks(c)
    }

    /** The activity's store owner and, if asked, its fragments' (reflection: androidx.fragment is optional). */
    private fun owners(activity: Activity, includeFragments: Boolean): List<Pair<String, ViewModelStoreOwner>> {
        val owners = mutableListOf<Pair<String, ViewModelStoreOwner>>()
        if (activity is ViewModelStoreOwner) owners += activity.javaClass.simpleName to activity
        if (includeFragments) addFragments(activity, "getSupportFragmentManager", owners, depth = 0)
        return owners
    }

    private fun addFragments(host: Any, managerGetter: String, into: MutableList<Pair<String, ViewModelStoreOwner>>, depth: Int) {
        if (depth > 4) return
        val manager = runCatching { host.javaClass.getMethod(managerGetter).invoke(host) }.getOrNull() ?: return
        val fragments = runCatching { manager.javaClass.getMethod("getFragments").invoke(manager) as? List<*> }
            .getOrNull().orEmpty()
        for (fragment in fragments.toList()) {
            if (fragment is ViewModelStoreOwner) into += fragment.javaClass.simpleName to fragment
            if (fragment != null) addFragments(fragment, "getChildFragmentManager", into, depth + 1)
        }
    }

    private fun lifecycleViewModelAvailable(): Boolean = try {
        Class.forName("androidx.lifecycle.ViewModelStoreOwner")
        true
    } catch (_: Throwable) {
        false
    }

    private fun onMain(block: () -> Unit) {
        try {
            android.os.Handler(android.os.Looper.getMainLooper()).post(block)
        } catch (_: RuntimeException) {
            // JVM tests: no main looper.
        }
    }

    fun stop() {
        if (!running.compareAndSet(true, false)) {
            synchronized(observed) { observed.values.forEach { it.cancel() }; observed.clear() }
            return
        }
        callbacks?.let { app?.unregisterActivityLifecycleCallbacks(it) }
        callbacks = null
        app = null
        synchronized(observed) {
            observed.values.forEach { it.cancel() }
            observed.clear()
        }
    }
}
