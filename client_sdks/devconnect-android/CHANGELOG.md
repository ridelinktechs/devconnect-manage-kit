# Changelog

## 1.3.0 (2026-12-07)

Protocol v2, with the DevConnect desktop that speaks it. Older desktops keep
working as long as no `pairingCode` is set: chunks and heartbeat turn on
only when the desktop announces them.

- **Pairing over Wi-Fi**: new `pairingCode` option. The app talks only to a
  desktop that proves it knows the code (HMAC of a fresh nonce); nothing but
  the handshake goes out before, and a desktop that fails it is skipped from
  then on.
- **Protocol v2**: handshake with nonce, capabilities and trust; heartbeat
  (`server:ping` / `client:pong`); every desktop command is answered with
  its correlationId (result, `client:command_ack` or
  `client:command_rejected`).
- **Breakpoints and replay with edits**: `server:network:replay` resends the
  original request (the last 100 are kept) or the desktop's edit, tagged
  `replayOf`; `server:breakpoints:update` and `server:breakpoint:resume`
  hold a request or its response so the desktop can continue, edit or abort
  it (`breakpointTimeoutMs`, default 60 s).
- **Ktor**: a real client plugin, so a Ktor app is captured like an OkHttp
  one.
- **Consumer rules and the INTERNET permission**: the library ships the R8
  rules it needs and declares the permission the socket needs, so an app
  doesn't have to.
- **Fixes**: the interceptors and the plugins stay out of the app's way;
  the body capture is capped per protocol v2; the app state is reported as
  it is, without flooding the timeline; crash reports survive the crash;
  the layout screenshot, the startup timing and the benchmark steps are
  right; a native frame mapped from the APK names its library; the Square
  and logcat loggers are joined instead of wrapped.

## 1.2.0 (2026-11-21)

- **Database inspector**: new `DevConnect.registerDatabase(name, query)`
  (with the `DatabaseQuery` type) lets the desktop's Database page list
  tables and run SQL.
- **Storage editing**: new `DevConnect.registerStorage(storageType, adapter)`
  (with the `StorageAdapter` type) lets the desktop's Storage page show,
  edit, delete and clear keys.
- **Layout inspector**: `server:layout:capture` returns the component tree
  plus a screenshot.
- **State controls**: the desktop can restore a snapshot or dispatch an
  action; the handlers run on the main thread.
- **Desktop commands**: open a URL or deep link, show the dev menu, add
  latency or go offline, and replay a request.
- **Mock server**: rules pushed from the desktop take effect.
- **Reports**: the crash handler, the ANR watchdog, the performance
  monitor, the memory-leak detector, the benchmark and the Compose state
  observer, with tests for each.

## 1.1.0 (2026-08-25)

- **Full library coverage**: HTTP auto-intercept for OkHttp, Retrofit and
  `HttpURLConnection`, with multipart and error-stream bodies.
- **State and storage**: reporters and auto-wrappers for Realm, Isar,
  MMKV, SharedPreferences, DataStore, SQLDelight and ObjectBox, plus the
  ViewModel auto-discovery and the Compose state observer.
- **Performance**: the performance monitor (FPS, jank, CPU, battery,
  thermal, disk, threads, ANR), the memory-leak detector, the benchmark
  and the async tracker.
- **History**: the device history is kept, with the status of each device
  and the tools to take a device offline or remove it.
- **Reload and hot restart** from the desktop.
- **Java facade**: `DevConnectJava` mirrors the Kotlin API, so a Java app
  doesn't need Kotlin.

## 1.0.0 (2026-03-23)

- The first published release of the Android SDK: it captures HTTP and the
  logcat, reports the device to the desktop app, and connects over a
  WebSocket to the desktop.
