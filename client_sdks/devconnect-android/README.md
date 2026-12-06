# DevConnect Manage Kit — Android SDK

[![Maven Central](https://img.shields.io/maven-central/v/io.github.buivietphi/devconnect-android)](https://central.sonatype.com/artifact/io.github.buivietphi/devconnect-android)
[![Android](https://img.shields.io/badge/Android-minSdk%2021-3DDC84?logo=android)](https://developer.android.com)
[![License: MIT](https://img.shields.io/badge/license-MIT-green)](https://github.com/ridelinktechs/devconnect-manage-kit/blob/main/LICENSE)
[![Desktop app](https://img.shields.io/badge/desktop%20app-macOS%20%7C%20Windows-1b57b0)](https://github.com/ridelinktechs/devconnect-manage-kit#download)

Debug your Android app (Kotlin or Java) with [DevConnect Manage Kit](https://github.com/ridelinktechs/devconnect-manage-kit): logs, network, state, storage, databases, crashes, performance and the layout inspector, live in one desktop app. One `installForApp` call turns on crash and ANR reports, ViewModel state and the performance monitors; requests need one OkHttp interceptor.

![Database: a SQL query and its rows](https://raw.githubusercontent.com/ridelinktechs/devconnect-manage-kit/main/docs/screenshots/database.png)

- [Requirements](#requirements)
- [Install](#install)
- [Quick start](#quick-start)
- [Configuration](#configuration)
- [Connecting](#connecting)
- [Features](#features): [Network](#network) · [Mock server](#mock-server) · [WebSocket](#websocket) · [GraphQL](#graphql) · [gRPC](#grpc) · [Logs](#logs) · [State](#state) · [Storage](#storage) · [Database](#database) · [Errors and crashes](#errors-and-crashes) · [Performance](#performance) · [Memory leaks](#memory-leaks) · [Benchmark](#benchmark) · [Display](#display) · [Async operations](#async-operations) · [Custom commands](#custom-commands) · [Layout inspector](#layout-inspector) · [Desktop commands](#desktop-commands)
- [Production safety](#production-safety)
- [Troubleshooting](#troubleshooting)
- [Links](#links)

## Requirements

| Requirement | Minimum |
| --- | --- |
| Android | minSdk 21 (Android 5.0) |
| compileSdk | 34, for the AndroidX lifecycle 2.11 the SDK depends on |
| Android Gradle Plugin | 8.1.1, for the same reason |
| Kotlin | 2.1, in Kotlin apps (the SDK is built with Kotlin 2.2) |

Libraries the SDK uses or works with. Gradle brings in the first row with
the SDK. The others are optional: the SDK compiles against them but doesn't
ship them, so each integration works when your app already has the library.

| Library | Used for |
| --- | --- |
| kotlinx-coroutines-android, org.json, kotlin-reflect, `androidx.lifecycle:lifecycle-livedata` | The SDK itself |
| OkHttp 4.12+ or 5.x | `okHttpInterceptor()`, `mockServerInterceptor()`, `newWebSocket(...)`, breakpoints, replay through your `OkHttpClient` |
| `androidx.lifecycle:lifecycle-viewmodel` (every AndroidX app has it) | ViewModel auto-discovery |
| Ktor 3.x client | `DevConnectKtor` / `ktorPlugin()` |
| Jetpack Compose runtime | `startComposeStateObserver(...)` |
| Apollo Kotlin 3 | `apolloInterceptor()` |
| gRPC (`io.grpc`) | `grpcClientInterceptor()` |

The AAR ships consumer R8 rules, so a release build that shrinks still
builds without any of the optional libraries.

## Install

The SDK is published to **Maven Central** as
`io.github.buivietphi:devconnect-android`. `mavenCentral()` is usually
already in your repository list; if you've stripped it down, add it back:

```kotlin
// settings.gradle.kts
dependencyResolutionManagement {
    repositories {
        google()
        mavenCentral()
    }
}

// app/build.gradle.kts
dependencies {
    implementation("io.github.buivietphi:devconnect-android:1.2.0")
}
```

With the Groovy DSL:

```groovy
// app/build.gradle
dependencies {
    implementation 'io.github.buivietphi:devconnect-android:1.2.0'
}
```

Gradle brings in the SDK's own runtime libraries with it; the optional ones
are listed under [Requirements](#requirements).

## Quick start

Start the SDK in your `Application.onCreate()`. It stays off unless
`enabled` is true, so pass `BuildConfig.DEBUG`
([Production safety](#production-safety)).

### Kotlin

`installForApp` is the fastest setup. One call turns on every auto-wiring
flag: crash and ANR detection, ViewModel state auto-discovery,
auto-intercepted logs (`println`), and the performance, memory-leak and
benchmark monitors.

```kotlin
class MyApp : Application() {
    override fun onCreate() {
        super.onCreate()
        DevConnect.installForApp(
            context = this,
            appName = "MyApp",
            enabled = BuildConfig.DEBUG,
            pairingCode = "K7QM-2PXA", // only for a device on Wi-Fi: see Pairing over Wi-Fi
        )
    }
}
```

Run the app on an emulator with the desktop app open: its logs, state,
errors and performance show up. Requests need one more line: the SDK
doesn't auto-wire Retrofit or your `OkHttpClient`, so add the
[OkHttp interceptor](#okhttp-and-retrofit). It doesn't plant a
[Timber](#timber) tree for you either. When OkHttp or Timber is on the
classpath, `installForApp` prints a one-time hint (via `android.util.Log`)
telling you how to wire them, under the names "Wiring OkHttp / Retrofit"
and "Wiring Timber".

For finer control over which auto-* flags are on, call
[`init`](#configuration) instead.

### Java

Java apps use `com.devconnect.DevConnectJava`, a Java-friendly facade that
exposes the SDK's public API as plain `static` methods and overloads the
most useful default-argument combinations, so you don't call every entry
point through `DevConnect.INSTANCE` with every default argument passed
positionally:

```java
import com.devconnect.DevConnectJava;

public class MyApplication extends Application {
    @Override public void onCreate() {
        super.onCreate();
        DevConnectJava.installForApp(this, "MyApp", BuildConfig.DEBUG);
    }
}
```

The full Java reference lives in [`docs/java-usage.md`](docs/java-usage.md).
The short version:

```java
// Lifecycle (on Wi-Fi: installForApp(this, "MyApp", BuildConfig.DEBUG, "K7QM-2PXA"))
DevConnectJava.installForApp(this, "MyApp", BuildConfig.DEBUG);
DevConnectJava.isConnected();
DevConnectJava.disconnect();

// Network — add to OkHttpClient.Builder (Retrofit, Firebase, OAuth2…)
OkHttpClient client = new OkHttpClient.Builder()
    .addInterceptor(DevConnectJava.okHttpInterceptor())
    .build();

// Logs
DevConnectJava.log("User logged in", "AuthService");
DevConnectJava.error("Network failed", "AuthService", stackTrace);
DevConnectJava.sendLog("info", "Custom", "MyTag", null);

// Storage reporters
SharedPrefsReporter sp = DevConnectJava.sharedPrefsReporter();
sp.reportWrite("token", "abc");

// Custom command (Java-friendly functional interface)
DevConnectJava.registerCommand("clearCache", args -> {
    // … do work …
    return java.util.Collections.singletonMap("cleared", true);
});

// Reload override (skip the default Activity.recreate)
DevConnectJava.setOnReloadRequest(() -> {
    // wipe in-memory state, then trigger your own reload
});
```

Without the facade, Java reaches the Kotlin `object` singleton through
`DevConnect.INSTANCE`, with the arguments in order:

```java
DevConnect.INSTANCE.installForApp(
    /* context     = */ this,
    /* appName     = */ "MyApp",
    /* appVersion  = */ BuildConfig.VERSION_NAME,
    /* host        = */ null,
    /* port        = */ 9090,
    /* enabled     = */ BuildConfig.DEBUG,
    /* versionCode = */ String.valueOf(BuildConfig.VERSION_CODE)
);
```

## Configuration

Use `init` instead of `installForApp` when you need fine-grained control
over which auto-* flags are turned on:

```kotlin
DevConnect.init(
    context = this,                   // required: an android.content.Context (your Application)
    appName = "MyApp",                // required: the app's name in the desktop
    appVersion = "1.0.0",             // default "1.0.0"
    versionCode = "42",               // default null: build number, sent with appVersion
    host = null,                      // default null: auto-detect; "192.168.1.5" = that desktop, never replaced
    port = 9090,                      // default 9090: the desktop's port
    auto = true,                      // default true: find the desktop when host is null; false = use 10.0.2.2
    enabled = BuildConfig.DEBUG,      // default false: off; BuildConfig.DEBUG keeps release builds off
    pairingCode = "K7QM-2PXA",        // default null: the desktop's code, for a device on Wi-Fi
    autoInterceptLogs = false,        // default false: true = auto-capture println()
    autoInterceptHttp = true,         // default true: only logs a hint: wrap HttpURLConnection yourself (see Network)
    autoPerformance = true,           // default true: auto-start the performance monitor
    autoMemoryLeak = true,            // default true: auto-start memory leak detection
    autoBenchmark = true,             // default true: auto-start the benchmark collector
    autoAnrWatchdog = true,           // default true: crash handlers + main-thread ANR watchdog
    autoViewModelDiscovery = true,    // default true: auto-discover StateFlow / LiveData on ViewModels
    maxBodyBytes = 256 * 1024,        // default 256 KB: captured text bodies are cut past this
    allowSecondaryProcesses = false,  // default false: main process only; true = also run in the app's other processes, each as its own device
    breakpointTimeoutMs = 60_000,     // default 60 s: a request held at a breakpoint goes on after this
)
```

`installForApp` takes `context`, `appName`, `appVersion`, `host`, `port`,
`enabled`, `versionCode` and `pairingCode` the same way, and turns every
`auto*` flag on.

Disable auto-intercept if you want manual control:

```kotlin
DevConnect.init(
    context = this,
    appName = "MyApp",
    enabled = BuildConfig.DEBUG,
    autoInterceptLogs = false,      // the default with init: send logs with DevConnect.sendLog() yourself
)
```

## Connecting

- **Emulator.** Nothing to set up: the SDK finds the desktop at `10.0.2.2`
  (Genymotion: `10.0.3.2`).
- **Device on USB.** Forward the port each time you plug the cable in, or
  click **Run ADB Reverse** in the desktop's **Settings → Connection**. The
  device then reaches the desktop through `127.0.0.1`:

  ```sh
  adb reverse tcp:9090 tcp:9090
  ```

- **Device on Wi-Fi.** Unless you pass `host`, the SDK finds the desktop
  itself: the desktop it used last (if it still answers with the same
  machine id), else the desktop's UDP beacon (port 41234), else, while the
  app is in the foreground, a scan of the device's Wi-Fi /24. A host counts
  only when it answers as DevConnect. The device also needs the desktop's
  [pairing code](#pairing-over-wi-fi).
- **An explicit `host`** (`host = "192.168.1.5"`) is used as given and never
  replaced by discovery.

An emulator or a device on USB reaches the desktop through this machine, so
everything works without a pairing code. A failed attempt is retried after
1 s, 2 s, 4 s … up to 30 s; a full discovery runs at most once a minute.

### Pairing over Wi-Fi

A physical device on Wi-Fi needs the desktop's pairing code
(**Settings → Connection**, format `XXXX-XXXX`):

```kotlin
DevConnect.installForApp(this, "MyApp", enabled = BuildConfig.DEBUG, pairingCode = "K7QM-2PXA")
```

Before it sends anything, the SDK checks that the desktop knows the code (an
HMAC of a fresh nonce; the code itself never travels). A desktop that fails
the check is disconnected and skipped until the app restarts, and logcat
shows `DevConnect: <host> failed the pairing check`. The code is trimmed and
upper-cased.

> [!IMPORTANT]
> A device on Wi-Fi without the pairing code still sends its logs and
> traffic, but with credentials masked, and every desktop command is refused
> ([Trust and masked data](#trust-and-masked-data)).

### Trust and masked data

| Connection | Trust | Desktop commands | Credentials |
| --- | --- | --- | --- |
| Emulator, `adb reverse` (loopback) | Local | Allowed | Shown |
| Wi-Fi with the desktop's `pairingCode` | Paired | Allowed | Shown |
| Wi-Fi without `pairingCode` | Not paired | Refused (`not_paired`) | `[REDACTED]` |

A desktop that isn't paired still sees logs and network traffic, but the
`Authorization`, `Proxy-Authorization`, `Cookie`, `Set-Cookie`,
`X-Api-Key` and `X-Auth-Token` headers arrive as `[REDACTED]`, and so do
query, form and JSON body fields whose name contains `token`, `password`,
`passwd`, `secret`, `apikey`, `api_key`, `authorization`, `cookie` or
`credential`. Every command from it (storage edits, SQL, replay, mocks,
breakpoints, layout, reload…) is refused.

> [!WARNING]
> Other names go out as they are: a body field called `api-key` (with a
> hyphen) or a header called `Api-Key` isn't masked. Pair the device if its
> traffic carries credentials under such names.

Whatever the connection, values of encrypted stores
(`EncryptedSharedPreferences`, MMKV with a crypt key) are sent as `***`, a
reported storage value whose key looks secret (`token`, `password`,
`secret`…) as `[REDACTED]`, password fields read as `••••` in **Layout**,
and a secure window (`FLAG_SECURE`) gets no screenshot.

## Features

### Network

Each request shows on the desktop's **Network** page. Captured text bodies
are cut at `maxBodyBytes` (256 KB by default; the app always gets the whole
body), other bodies over 1 MB show as `<N bytes>`, and streams (SSE,
NDJSON) as `<stream>`.

> [!IMPORTANT]
> The SDK can't wire your HTTP client for you: nothing is captured until you
> add the OkHttp interceptor, the Ktor plugin or the `HttpURLConnection`
> wrapper below.

#### OkHttp and Retrofit

You build your `OkHttpClient` inside a DI module (Hilt, Koin, Dagger), where
the SDK has no hook to reach it. Add `DevConnect.okHttpInterceptor()` once
in the same `Builder` chain and every call made with that client goes
through the inspector: Retrofit's, and Glide, Coil, Firebase or OAuth2 calls
that use it.

```kotlin
// OkHttp: every call made with this client (Retrofit, Firebase, OAuth2, Glide, Coil)
val client = OkHttpClient.Builder()
    .addInterceptor(DevConnect.okHttpInterceptor())
    .build()

// Retrofit (Hilt / Dagger module)
@Provides @Singleton
fun provideRetrofit(client: OkHttpClient): Retrofit = Retrofit.Builder()
    .baseUrl(BuildConfig.API_BASE_URL)
    .client(client)
    .addConverterFactory(MoshiConverterFactory.create())
    .build()
```

#### Ktor

```kotlin
// Ktor 3.x
val client = HttpClient {
    install(DevConnect.ktorPlugin()) // or install(DevConnectKtor)
}
```

#### HttpURLConnection and Volley

Android can't capture `HttpURLConnection` on its own (`autoInterceptHttp`
only logs a reminder to **Console**), so wrap each connection:

```kotlin
val conn = DevConnectHttpURLConnection.open("https://api.example.com/data")

// Volley
val stack = object : HurlStack() {
    override fun createConnection(url: URL): HttpURLConnection =
        DevConnectHttpURLConnection.wrap(super.createConnection(url))
}
```

#### Replay, edit and resend

From the desktop you can **replay** a request as it was, or **edit & resend**
it. A request captured by `okHttpInterceptor()` goes out again through your
own `OkHttpClient` and its interceptors (the SDK remembers the last 100
calls). Any other request is sent again from the desktop's copy, so one
whose body the desktop only has cut or as a placeholder can't be replayed
unedited.

#### Breakpoints

Rules in **Network → Breakpoints** hold a matching request made through
`okHttpInterceptor()`, or its response, until you edit it, continue or
abort it; an aborted call fails with `Aborted by DevConnect breakpoint`. A
request not resumed within `breakpointTimeoutMs` (60 s) goes on unmodified.

### Mock server

Rules you save in the desktop's **Mock** page reach the app over the
websocket when you click **Push all**; each mocked request is listed in
**Network → Mock Audit**. Add the mock interceptor to your OkHttp client,
**after** DevConnect's own interceptor so mocked responses still show in
**Network**:

```kotlin
val client = OkHttpClient.Builder()
    .addInterceptor(DevConnect.okHttpInterceptor())
    .addInterceptor(DevConnect.mockServerInterceptor())
    .build()
```

A request that matches an enabled rule (method + URL regex + optional
header regexes, within the rule's device scope and before its
`expiresAt`) gets the canned response, after the optional delay, instead
of going to the network. Push rules programmatically with
`DevConnect.installMockRulesFromJson(json)`, a JSON array of rules.

### WebSocket

Open OkHttp WebSockets through `DevConnect.newWebSocket` to stream their
open, frame and close events (`client:ws_*`) to **Network → Protocols**,
including the frames your app sends:

```kotlin
val ws = DevConnect.newWebSocket(client, request, listener)
ws.send("subscribe") // shows as a sent frame
```

Your `listener` gets that same `ws` in its callbacks, so sends made there
are captured too. `client.newWebSocket(request, devConnectWrap(listener))`
still works, but only sees incoming frames, open and close.
`DevConnect.webSocketListener()` is a listener that only reports, for a
socket whose events your app doesn't handle.

A WebSocket client that isn't OkHttp (`java.net.http`, a third-party
library) can report its events by hand. `direction` is `send` or
`receive`; `opcode` is `text` or `binary`:

```kotlin
import com.devconnect.interceptors.DevConnectWebSocketHelper

DevConnectWebSocketHelper.reportOpen(url)
DevConnectWebSocketHelper.reportFrame(url, direction = "receive", opcode = "text", payload = message)
DevConnectWebSocketHelper.reportClose(url, code = 1000, reason = "done")
```

### GraphQL

Add the interceptor when you build your Apollo client:

```kotlin
// Apollo Kotlin 3
val apolloClient = ApolloClient.Builder()
    .serverUrl("https://api.example.com/graphql")
    .addInterceptor(DevConnect.apolloInterceptor())
    .build()
```

Each operation shows in **Network → Protocols** with its variables, latency
and outcome: data, GraphQL errors or the transport error.

### gRPC

```kotlin
// gRPC (io.grpc.ClientInterceptor)
channel = ManagedChannelBuilder.forAddress(host, port)
    .intercept(DevConnect.grpcClientInterceptor())
    .build()
```

Each call shows in **Network → Protocols** with its service and method,
status, latency, and request and response sizes; message contents aren't
sent.

### Logs

Logs show on the desktop's **Console** page. With `autoInterceptLogs` (on
with `installForApp`), `System.out` and `System.err` `println` output is
captured too. Log directly with `DevConnect.log`, `debug`, `warn` and
`error` (each takes a `tag` and `metadata`), or forward a logging library
as below.

#### Tagged logger

```kotlin
val log = DevConnect.logger("Auth")
log.info("Signed in", mapOf("userId" to 42))
log.exception(e, "Refresh failed")   // message plus the stack trace
```

`debug`, `info`, `warn` and `error` take an optional `metadata` map;
`error` also takes a `stackTrace`.

#### android.util.Log

`DCLog` mirrors `android.util.Log` (`v`, `d`, `i`, `w`, `e`, `wtf`) and
sends each line to DevConnect as well as logcat:

```kotlin
// Drop-in replacement for android.util.Log
import com.devconnect.interceptors.DCLog as Log

Log.d("MyTag", "Hello")       // -> Logcat + DevConnect
Log.e("MyTag", "Error", exception)
```

#### Timber

The SDK does not auto-plant a Timber tree: `Timber.plant()` is an explicit
action in your `Application.onCreate()` and the SDK can't safely do it for
you. Plant a `Tree` that forwards to `DevConnect.sendLog(...)` through
`DevConnectTimberHelper`, which maps Timber's priority to a level:

```kotlin
import com.devconnect.interceptors.DevConnectTimberHelper

class DevConnectTree : Timber.Tree() {
    override fun log(priority: Int, tag: String?, message: String, t: Throwable?) {
        DevConnectTimberHelper.log(priority, tag, message, t)
    }
}

class MyApp : Application() {
    override fun onCreate() {
        super.onCreate()
        Timber.plant(DevConnectTree())
        Timber.plant(Timber.DebugTree())  // optional: also keep logcat
        DevConnect.installForApp(this, "MyApp", enabled = BuildConfig.DEBUG)
    }
}
```

#### Kermit

Kermit isn't a dependency of the SDK, so `DevConnect.kermitWriter()` (a
`DevConnectKermitWriter`) can't be a `LogWriter` itself. Add a `LogWriter`
that forwards to it; each log keeps its severity, tag and the throwable's
stack trace:

```kotlin
// Kermit (KMP): a LogWriter that forwards to DevConnect
val devConnect = DevConnect.kermitWriter()
Logger.addLogWriter(object : LogWriter() {
    override fun log(severity: Severity, message: String, tag: String, throwable: Throwable?) =
        devConnect.log(severity.name, message, tag, throwable)
})
```

#### Napier

The same for Napier: your `Antilog` forwards to `DevConnect.napierAntilog()`
(a `DevConnectNapierAntilog`). A log without a tag gets the tag `Napier`,
and a throwable's message is added to the text, with its stack trace:

```kotlin
// Napier (KMP): an Antilog that forwards to DevConnect
val antilog = DevConnect.napierAntilog()
Napier.base(object : Antilog() {
    override fun performLog(priority: LogLevel, tag: String?, throwable: Throwable?, message: String?) =
        antilog.performLog(priority.name, tag, throwable, message)
})
```

#### Square logcat

Install it once DevConnect has started (it does nothing while DevConnect
is off); every `logcat { }` call then reaches the **Console** page too:

```kotlin
import com.devconnect.interceptors.DevConnectLogcatInterceptor

DevConnectLogcatInterceptor.install()   // after DevConnect.installForApp / init
logcat { "User logged in" }
logcat(LogPriority.WARN) { "Token expiring soon" }
```

### State

State changes show on the desktop's **State** page: `StateFlow` and
`LiveData` (observed by hand or found on ViewModels), Compose state, and
anything you report by hand.

#### StateFlow and LiveData

```kotlin
// ViewModel + StateFlow
val observer = DevConnect.stateObserver()
observer.observe(lifecycleScope, viewModel.state, "UserState")

// LiveData
observer.observe(viewLifecycleOwner, viewModel.userLiveData, "UserLiveData")

// Any other Flow: each emitted value
observer.observeFlow(lifecycleScope, repository.events, "Events")
```

#### Auto-discovery

When `autoViewModelDiscovery = true` (the default for `installForApp`),
each time an Activity resumes the SDK walks its `ViewModelStore` and those
of its AndroidX fragments, and reports every new value of the
`StateFlow`/`LiveData` properties of their ViewModels. Each ViewModel
instance is observed once, until it's cleared. A fragment shown after its
activity resumed is picked up at the activity's next resume. You don't need
to call `stateObserver().observe(...)` per ViewModel.

Turn it off if you only want to expose a small subset of state:

```kotlin
DevConnect.init(
    context = this,
    appName = "MyApp",
    enabled = BuildConfig.DEBUG,
    autoViewModelDiscovery = false,
)
DevConnect.stateObserver().observe(lifecycleScope, viewModel.userState, "UserState")
```

#### Jetpack Compose

Opt in with `DevConnect.startComposeStateObserver(context)` (after `init`)
to see `mutableStateOf` values on the **State** page next to
ViewModel/StateFlow/LiveData. Each state's latest value is reported at most
every 250 ms, off the main thread, labelled by its value's type
(`Compose::String@1a2b3c`). `ComposeStateObserver.stop()` ends it.

#### Report by hand

For a store that isn't a `StateFlow` or `LiveData` (a reducer, an MVI store,
your own class), report each action, or send the whole state at once:

```kotlin
DevConnect.reportStateChange(
    stateManager = "CartStore",
    action = "addItem",
    previousState = mapOf("items" to 1),
    nextState = mapOf("items" to 2),
)

DevConnect.sendStateSnapshot("CartStore", mapOf("items" to 2, "total" to 19.98))
```

#### Controls from the desktop

**State → Controls** watches state paths with no app code. Restoring a
snapshot and dispatching an action call these handlers, on the main thread,
so they can update views and LiveData directly:

```kotlin
// Restore: apply a snapshot sent from the desktop
DevConnect.onStateRestore = { state -> viewModel.restore(state) }

// Dispatch action: the desktop sends a map such as {"type": "LOGOUT"}
DevConnect.onReduxDispatch = { action -> viewModel.handle(action) }
```

Values arrive as maps and lists; a JSON `null` member is left out of its map,
so reading that key gives `null`. A throw in either handler shows in the
desktop's **Console**.

### Storage

SharedPreferences and MMKV have two options, chosen per store: **auto**
(wrap once, everything reported) or **manual** (you control what gets
reported). DataStore, Realm and ObjectBox are reported by hand, and Realm
also has wrappers. Room and SQLDelight are under [Database](#database).
Operations show on the desktop's **Storage** page.

#### SharedPreferences

```kotlin
// Option 1: Auto — wrap once, all get/put/remove auto-reported.
// The name keeps each wrapped file apart on the Storage page.
val prefs = DevConnectSharedPrefs.wrap(
    context.getSharedPreferences("my_prefs", Context.MODE_PRIVATE),
    name = "my_prefs",
)
prefs.edit().putString("token", "abc").apply()  // auto-reported
prefs.getString("token", null)                   // auto-reported

// Option 2: Manual — keep the plain SharedPreferences, report only what you want
val sp = DevConnect.sharedPrefsReporter()
prefs.edit().putString("token", "abc").apply()
sp.reportWrite("token", "abc")                   // only this gets reported
```

#### MMKV

```kotlin
// Option 1: Auto
val mmkv = com.devconnect.wrappers.DevConnectMMKV.wrap(MMKV.defaultMMKV())
mmkv.encode("token", "abc")   // auto-reported
mmkv.decodeString("token")     // auto-reported

// Option 2: Manual — keep the plain MMKV
val reporter = DevConnect.mmkvReporter()
mmkv.encode("token", "abc")
reporter.reportWrite("token", "abc")
```

#### DataStore

```kotlin
val ds = DevConnect.dataStoreReporter()
ds.reportWrite("darkMode", true)
ds.reportRead("darkMode", true)
```

#### Realm

```kotlin
val realm = DevConnect.realmReporter()
realm.reportWrite("User", mapOf("name" to "John"))
realm.reportQuery("User", results)
realm.reportDelete("User", mapOf("id" to 1))
```

Or wrap Realm calls: each wrapper runs the block, reports it and returns its
result.

```kotlin
import com.devconnect.wrappers.DevConnectRealm

DevConnectRealm.wrapWrite("User") { realm.writeBlocking { copyToRealm(user) } }
val users = DevConnectRealm.wrapQuery("User") {
    realm.query<User>().find().map { mapOf("name" to it.name) }   // the list is what's reported
}
DevConnectRealm.wrapDelete("User") { realm.writeBlocking { findLatest(user)?.let { delete(it) } } }
DevConnectRealm.wrapTransaction("Migrate users", affectedObjects = 42)
```

#### ObjectBox

```kotlin
val obx = DevConnect.objectBoxReporter()
obx.reportWrite("User", mapOf("name" to "John"))
obx.reportQuery("User", results)
```

#### Other stores

Any other store reports with one call; `operation` is `read`, `write`,
`delete` or `clear`:

```kotlin
DevConnect.reportStorageOperation(storageType = "file_cache", key = "user:1", value = mapOf("name" to "Ann"), operation = "write")
```

#### Edit from the desktop

**Storage → Key-Value** lists, edits, deletes and clears the stores wrapped
with `DevConnectSharedPrefs` / `DevConnectMMKV`. For any other, register a
`StorageAdapter`:

```kotlin
DevConnect.registerStorage("settings", object : DevConnect.StorageAdapter {
    override fun getAll() = store.all()
    override fun set(key: String, value: Any?) = store.put(key, value)
    override fun remove(key: String) = store.remove(key)
    override fun clear() = store.clear()
})
```

### Database

Room and SQLDelight are reported by hand: call the reporter after each query
or write. Their queries show on the **Storage** page; to browse the tables
themselves, register the database ([Browse from the desktop](#browse-from-the-desktop)).

#### Room

```kotlin
val room = DevConnect.roomReporter()
room.reportQuery("SELECT * FROM users", results)
room.reportInsert("users", rowId)
```

#### SQLDelight

```kotlin
val sdl = DevConnect.sqlDelightReporter()
sdl.reportQuery("SELECT * FROM users", results)
sdl.reportExecute("INSERT INTO users (name) VALUES (?)", mapOf("name" to "John"))
```

#### Browse from the desktop

Let the desktop's **Database** page browse your SQLite tables and run SQL:
pass a function that runs one statement and returns its cursor (the SDK
reads and closes it):

```kotlin
DevConnect.registerDatabase("app.db") { sql -> db.rawQuery(sql, null) }
// Room
DevConnect.registerDatabase("room") { sql -> roomDb.openHelper.readableDatabase.query(sql) }
```

From Java: `DevConnectJava.registerDatabase("app.db", sql -> db.rawQuery(sql, null));`.
Results are capped at 1000 rows.

### Errors and crashes

When `autoAnrWatchdog = true` (the default), `init` installs the crash
handlers first thing, and a daemon thread pings the main `Looper` and
reports an `anr` metric when the main thread is blocked for ≥6 seconds,
with the main thread's stack (not while a debugger is attached).

Uncaught Java/Kotlin exceptions and native crashes (SIGSEGV, SIGABRT, SIGBUS,
SIGFPE, SIGILL, SIGSYS, SIGTRAP) are written to a file as the app dies and
show on the desktop's **Errors** page when the app next connects, at the
time they happened; a Java crash while connected shows at once. Native
frames read like a tombstone's (`#00 pc 0000000000012345  /data/app/…/libfoo.so`).
Crash handlers installed before DevConnect (Crashlytics, Sentry) still run.

Report an exception you caught with
`com.devconnect.plugins.ErrorMonitor.reportCaughtException(e)`; it needs the
crash handlers on (`autoAnrWatchdog`).

### Performance

With `autoPerformance` (on by default) the desktop's **Perf** page fills in
on its own: FPS, jank frames, frame build time, CPU, memory (JVM and native
heap), threads and startup time. Report your own metrics too:

```kotlin
DevConnect.reportPerformanceMetric(metricType = "fps", value = 58.5, label = "Main Thread FPS")
```

To sample at other rates, pass `autoPerformance = false` to `init` and start
the monitor yourself:

```kotlin
import com.devconnect.plugins.PerformanceMonitorOptions
import com.devconnect.plugins.startPerformanceMonitor
import com.devconnect.plugins.stopPerformanceMonitor

startPerformanceMonitor(this, PerformanceMonitorOptions(
    fpsInterval = 1_000,       // ms between FPS reports (default 2000)
    memoryInterval = 5_000,    // ms
    cpuInterval = 3_000,       // ms
    systemInterval = 10_000,   // ms: battery, threads, disk, thermal
    jankThresholdMs = 32.0,    // a slower frame is reported as jank
))
stopPerformanceMonitor()
```

### Memory leaks

The leak detector (`autoMemoryLeak`, on by default) reports to the
desktop's **Leaks** page. Report your own:

```kotlin
DevConnect.reportMemoryLeak(
    leakType = "growing_collection",
    severity = "critical", // info, warning or critical
    objectName = "imageCache",
    detail = "Map grows without bound: 15,200 entries, expected under 500",
    retainedSizeBytes = 48_000_000,
)
```

From Java: `DevConnectJava.reportMemoryLeak("growing_collection", "critical", "imageCache");`

To check at another rate, pass `autoMemoryLeak = false` to `init` and start
the detector with the `Application`, which it needs to watch activities:

```kotlin
com.devconnect.plugins.startMemoryLeakDetector(this, com.devconnect.plugins.MemoryLeakDetectorOptions(
    checkInterval = 10_000,         // ms between heap samples
    heapGrowthThresholdMB = 20.0,   // steady growth past this across the samples is reported
    maxSnapshots = 10,              // samples compared
))
com.devconnect.plugins.stopMemoryLeakDetector()
```

### Benchmark

With `autoBenchmark` (on by default) the desktop's **Bench** page times the
app's startup and each stay in the background. Time your own flows step by
step:

```kotlin
DevConnect.benchmarkStart("loadHome")
fetchUser()
DevConnect.benchmarkStep("loadHome")
fetchPosts()
DevConnect.benchmarkStop("loadHome")
```

Or time a screen; the returned function stops the timer:

```kotlin
val stop = com.devconnect.plugins.benchmarkScreen("HomeScreen")
// ... once the screen is shown
stop()
```

Or time a suspend block; the run is sent even when the block throws:

```kotlin
val user = com.devconnect.plugins.benchmarkAsync("loadUser") { api.fetchUser() }
```

To time only one of the two automatic benchmarks, pass `autoBenchmark = false`
to `init` and set it up yourself with the `Application`:

```kotlin
com.devconnect.plugins.setupAppBenchmark(this, com.devconnect.plugins.AppBenchmarkOptions(
    trackStartup = true,     // process start to the first frame
    trackAppState = false,   // each stay in the background
))
```

### Display

Send any value to watch on the desktop's **Display** page; each call adds a
snapshot:

```kotlin
DevConnect.display(
    "Feature Flags",
    value = mapOf("newCheckout" to true, "wishlist" to false),
    preview = "newCheckout on · wishlist off",
)
```

From Java: `DevConnectJava.display("Feature Flags", flags, "newCheckout on");`

### Async operations

Report the start and the end of async work; the desktop's **Async** page
shows each with its duration:

```kotlin
DevConnect.reportAsyncOperation("background_job", "syncCart", "start")
syncCart()
DevConnect.reportAsyncOperation("background_job", "syncCart", "resolve", duration = 840)
// or "reject", with error = "..."
```

From Java: `DevConnectJava.reportAsyncOperation("background_job", "syncCart", "resolve", 840L, null, null, null);`

### Custom commands

```kotlin
DevConnect.registerCommand("clearCache") { args ->
    mapOf("cleared" to true)
}
```

Registered commands show up on the desktop's **Commands** page, where you
run them with optional JSON args and see what they return (a throw shows as
the error). The handler runs off the main thread.

### Layout inspector

Nothing to set up: the desktop's **Layout** page captures a screenshot of
the current activity and its view tree, with each view's bounds,
properties, padding and margin (Compose content shows as its `ComposeView`).
Click **Capture** whenever you want the current screen;
[the desktop guide](https://github.com/ridelinktechs/devconnect-manage-kit/blob/main/docs/guide.md#layout-inspector)
covers picking elements, zooming and measuring.

> [!NOTE]
> Password fields read as `••••`, and a secure window (`FLAG_SECURE`) gets no
> screenshot ([Trust and masked data](#trust-and-masked-data)).

### Desktop commands

| Command | Android |
| --- | --- |
| Reload / restart | Recreates the current activity, or runs your `onReloadRequest` (below). |
| Open URL | Opens the URL in this app (an `ACTION_VIEW` intent limited to the app's package), the way a tap on one of its links does. |
| Network conditions | Adds latency to the requests of `okHttpInterceptor()` and the Ktor plugin, or fails them like a dead network (**Offline**). |
| Dev menu | Not on Android: answered `unsupported`. |

The desktop's reload (<kbd>⌘</kbd> <kbd>R</kbd>, or <kbd>Ctrl</kbd> <kbd>R</kbd>
on Windows; add <kbd>Shift</kbd> for a restart) recreates the current
activity: the closest Android has to a hot reload. To wipe in-memory state
first, set your own handler, which then does the reload itself:

```kotlin
DevConnect.onReloadRequest = {
    viewModelCache.clear()
    startActivity(
        Intent(this, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK),
    )
}
```

Every command is answered (`client:command_ack`, a result, or
`client:command_rejected` with the reason), so the desktop can tell what
happened.

## Production safety

`enabled` defaults to `false`: the SDK runs only where you turn it on, so
pass `BuildConfig.DEBUG` to keep it out of release builds. Disabled, there's
no socket, no monitors, no crash handlers, and the interceptors and
wrappers pass everything straight through.

```kotlin
DevConnect.init(context = this, appName = "MyApp", enabled = BuildConfig.DEBUG)
```

Turned on in a non-debuggable build, the SDK still runs and logs a warning
to logcat.

> [!WARNING]
> Don't turn DevConnect on in a build you ship: it sends requests, headers
> and bodies to the desktop. Never pass `enabled = true` there.

## Troubleshooting

- **Nothing reaches the desktop.** Check that `enabled` is true in this
  build (`BuildConfig.DEBUG` is false in release) and that the desktop's
  server is running: its All Events header shows the port. If you changed
  the desktop's port, pass the same `port`. `DevConnect.isConnected()` tells
  you whether the app got through.
- **The emulator doesn't connect.** It reaches the desktop at `10.0.2.2`
  (Genymotion: `10.0.3.2`) with no setup.
- **A device on USB doesn't connect.** `adb reverse tcp:9090 tcp:9090` lasts
  until the cable is unplugged; run it again, or click **Run ADB Reverse**
  in the desktop's **Settings → Connection**.
- **A device on Wi-Fi doesn't connect.** It has to reach the desktop's
  network; guest and office networks often keep devices apart, so use USB
  or pass the desktop's IP as `host`. Let DevConnect through the desktop's
  firewall (TCP 9090).
- **No cleartext setting needed.** The SDK talks to the desktop over its own
  socket, which Android's cleartext rules don't cover, so you don't need
  `usesCleartextTraffic` or a network security config for it.
- **`DevConnect: <host> failed the pairing check`.** Logcat shows this when
  the `pairingCode` doesn't match the desktop's, for example after
  **Regenerate**. Copy it again from **Settings → Connection**; the app
  skips that desktop until it restarts.
- **Headers show `[REDACTED]` and desktop commands are refused.** The device
  is on Wi-Fi without `pairingCode` ([Trust and masked data](#trust-and-masked-data)).
- **Requests are missing.** Add `DevConnect.okHttpInterceptor()` to every
  `OkHttpClient` you build, install the Ktor plugin or wrap
  `HttpURLConnection` ([Network](#network)). WebSockets need
  [`DevConnect.newWebSocket`](#websocket).
- **Logs are missing.** `android.util.Log` calls don't reach the desktop:
  import [`DCLog`](#androidutillog) as `Log`, plant the [Timber](#timber)
  tree, or forward Kermit or Napier. `println` is captured only with
  `autoInterceptLogs` (on with `installForApp`, off by default with `init`).
- **A crash doesn't show.** The crash handlers are installed only with
  `autoAnrWatchdog` (on by default). A crash is written to a file as the app
  dies and sent the next time it connects, so open the app again after a
  crash.
- **A service in another process sends nothing.** The SDK runs only in the
  app's main process; pass `allowSecondaryProcesses = true` to `init` to run
  it in the others too.

## Links

- [Download the desktop app](https://github.com/ridelinktechs/devconnect-manage-kit#download)
- [Desktop guide](https://github.com/ridelinktechs/devconnect-manage-kit/blob/main/docs/guide.md)
- [Source code](https://github.com/ridelinktechs/devconnect-manage-kit/tree/main/client_sdks/devconnect-android)
- [Report an issue](https://github.com/ridelinktechs/devconnect-manage-kit/issues)

## License

MIT. See [LICENSE](https://github.com/ridelinktechs/devconnect-manage-kit/blob/main/LICENSE).
