# DevConnect Manage Kit — iOS SDK

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![iOS](https://img.shields.io/badge/iOS-14%2B-000000?logo=apple)](https://developer.apple.com)

Debug your native iOS app (Swift or Objective-C, UIKit or SwiftUI) with
[DevConnect Manage Tool](https://github.com/ridelinktechs/devconnect-manage-kit):
logs, network, state, storage, databases, crashes, performance and the layout
inspector in one desktop app.

## Install

Swift Package Manager. In Xcode: **File › Add Package Dependencies…**, enter

```
https://github.com/ridelinktechs/devconnect-manage-kit
```

and add the **DevConnect** library to your app target. In a `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/ridelinktechs/devconnect-manage-kit", branch: "main"),
],
targets: [
    .target(name: "MyApp", dependencies: [
        .product(name: "DevConnect", package: "devconnect-manage-kit"),
    ]),
]
```

Requires iOS 14+ and Swift 5.9+ (Xcode 15+). No third-party dependencies.

## Quick Start

```swift
import DevConnect

func application(_ application: UIApplication,
                 didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
    DevConnect.start(appName: "MyApp")   // Simulator: connects to this Mac
    DevConnect.enableNetworkCapture()    // URLSession.shared + sessions created afterwards
    DevConnect.log("App started")
    return true
}
```

SwiftUI: call the same lines from your `App`'s `init()`.

Call `start` once, early, on the main thread. In a build compiled without
`DEBUG` it does nothing (see [Production safety](#production-safety)).

### `start` parameters

```swift
DevConnect.start(
    appName: "MyApp",          // default: CFBundleDisplayName / CFBundleName
    appVersion: "1.2.0",       // default: CFBundleShortVersionString (CFBundleVersion is sent as versionCode)
    host: nil,                 // nil = Simulator: this Mac, device: discovery. "192.168.1.5" = that desktop, never replaced
    port: 9090,
    pairingCode: "K7QM-2PXA",  // from the desktop's Settings → Connection (needed over Wi-Fi)
    enabled: DevConnect.isDebugBuild,
    options: DevConnectOptions(
        captureStdio: false,         // also send print()/NSLog output to the Console page
        performanceMonitor: true,    // FPS, memory footprint, CPU
        crashReporting: true,        // uncaught exceptions + fatal signals, reported next launch
        maxBodyBytes: 256 * 1024,    // captured text bodies are cut past this
        breakpointTimeoutMs: 60_000  // a held request goes on unmodified after this
    )
)

DevConnect.stop()       // disconnect and stop the monitors
DevConnect.isStarted    // started and enabled (connected or still trying)
DevConnect.sdkVersion   // "0.1.0"
```

## Physical devices: pairing and discovery

On the Simulator the SDK connects to `127.0.0.1`: a local, trusted session.

On a device it finds the desktop itself (unless you pass `host`): the desktop
it used last (if it still answers with the same machine id), else the
desktop's UDP beacon (port 41234), else a scan of the Wi-Fi /24 that only
accepts hosts answering as DevConnect. A failed attempt is retried after 1 s,
2 s, 4 s … up to 30 s; a full discovery runs at most once a minute and never
while the app is in the background.

**Pairing.** Over Wi-Fi, pass the code shown in the desktop's
**Settings → Connection** as `pairingCode` (case and spaces don't matter).
The desktop must then prove it knows the code (an HMAC of a fresh nonce)
before the SDK sends anything: a desktop that can't is disconnected and
skipped until the app restarts, with one `DevConnect: <host> failed the
pairing check` line in the Xcode console.

Without a pairing code a Wi-Fi session is **not paired**: it still gets your
logs and traffic, but credential headers (`Authorization`,
`Proxy-Authorization`, `Cookie`, `Set-Cookie`, `X-Api-Key`, `X-Auth-Token`)
are sent as `[REDACTED]` and every desktop command (storage edits, mocks,
breakpoints, replay, open URL…) is refused.

**Info.plist and entitlements for a device:**

| What | Why |
|---|---|
| `NSLocalNetworkUsageDescription` | iOS 14+ asks before an app talks to the local network (discovery and the connection itself). |
| `com.apple.developer.networking.multicast` entitlement | Needed to receive the desktop's UDP broadcast beacon on a device. It must be requested from Apple; without it the SDK falls back to the Wi-Fi scan, or pass `host`. |
| `NSAppTransportSecurity` → `NSAllowsLocalNetworking = YES` | The desktop speaks plain `ws://` / `http://` on your LAN. Add it to your Debug Info.plist if ATS blocks the connection. |

The Simulator needs none of these.

## Logs

```swift
DevConnect.log("Plain info", tag: "Auth")
DevConnect.debug("Details", metadata: ["userId": 42])
DevConnect.info("Info")
DevConnect.warn("Careful", tag: "Cache")
DevConnect.error("Failed", metadata: ["error": someError])   // errors are sent as {name, message}
```

`metadata` is any JSON-like dictionary; dates go as ISO-8601, `Data` as its
size, `Encodable` values encoded. With `captureStdio: true`, `print` output
(tag `stdout`) and stderr such as `NSLog` (tag `stderr`) also reach the
Console page, while still showing in Xcode.

## Network

```swift
DevConnect.enableNetworkCapture()
// Captures URLSession.shared and every session made afterwards from
// URLSessionConfiguration.default or .ephemeral (Alamofire's default session too,
// if it's created after this call).

let configuration = MyFactory.makeConfiguration()
DevConnect.installNetworkCapture(in: configuration)   // any other configuration
```

Call both after `start`. Each request shows on the Network page with its
timings, headers and bodies: text up to `maxBodyBytes` (then cut, marked
`bodyTruncated`), binary up to 1 MB as a `data:` URL (images show as
pictures), larger binary as `<N bytes>`.

From the desktop you can also:

- **Mock** responses: rules (method, URL regex, optional header regexes,
  device scope, expiry) answer matching requests with a status, headers,
  body and delay; each one is listed in **Mock Audit**.
- **Throttle**: add latency or go offline (requests fail as without a network).
- **Replay** or **edit & resend** a request. The SDK keeps the last 100
  requests as the app sent them (real headers and body bytes), so a replay
  is exact even when the desktop only saw a cut body.
- **Breakpoints** (paired or local sessions): hold matching requests before
  they go out and/or before their response reaches the app, edit method,
  URL, headers, body or status, continue or abort. A request not resumed
  within `breakpointTimeoutMs` goes on unmodified.

Captured requests go out through a session DevConnect makes from a copy of
your session's configuration, without the capture: your cookie store, cache,
credential storage, proxy and other settings apply as they would without
DevConnect, and authentication challenges (certificate pinning, client
certificates, credentials) are still answered by your session's delegate.
Each configuration gets its own connections, so a certificate one session's
delegate accepts isn't trusted for another. Sessions made from one
configuration object, or from a copy of it (like `session.configuration`),
share its forwarding session — call `installNetworkCapture(in:)` on a copy
you change to give it its own. A forwarding session lasts as long as the
app. Not captured: upload tasks (`uploadTask`, `upload(for:from:)`),
background sessions, and WebSocket/stream tasks.

## Errors and crashes

```swift
do { try save() } catch { DevConnect.reportError(error, metadata: ["screen": "Settings"]) }
```

With `crashReporting` on (the default), uncaught Objective-C exceptions and
fatal signals (`SIGSEGV`, `SIGABRT`, `SIGBUS`, `SIGILL`, `SIGFPE`, `SIGTRAP` —
which is how Swift runtime errors end — and `SIGSYS`) are written to a file
as the app dies (async-signal-safe), then the handlers that were installed
before (Crashlytics, Sentry…) run as usual. The next time the app connects,
each recorded crash shows on the Errors page. Signal crashes carry raw
return addresses; symbolicate them with `atos` and the build's dSYM.

## State

```swift
DevConnect.reportStateChange(stateManager: "store", action: "login",
                             previousState: ["user": NSNull()], nextState: ["user": "ann"])

DevConnect.onStateRestore = { state in store.replace(with: state) }   // "Restore" on the desktop
DevConnect.onDispatch = { action in store.dispatch(action) }          // "Dispatch" on the desktop
```

Both handlers run on the main thread; the desktop is told the command was
applied (or that the app has no handler).

## Display, async operations, benchmarks

```swift
DevConnect.display("Cart", value: ["items": 3, "total": 42.5], preview: "3 items")

DevConnect.reportAsyncOperation(operationType: "background_job", description: "Sync",
                                status: "start")                       // then "resolve" / "reject"

DevConnect.benchmarkStart("Checkout")
DevConnect.benchmarkStep("Checkout", "Validated cart")
DevConnect.benchmarkStep("Checkout")                                   // "step 2"
DevConnect.benchmarkStop("Checkout")                                   // sends the run with its steps
```

## Custom commands

```swift
DevConnect.registerCommand("clearCache") { args in
    ImageCache.shared.removeAll()
    return ["cleared": true]          // shown as the result; a thrown error shows as the error
}
```

The handler runs on the main thread with the arguments typed on the desktop's
Commands panel. Registered commands are listed there as soon as the app
connects.

## Storage

```swift
DevConnect.observeUserDefaults()                                   // UserDefaults.standard
DevConnect.observeUserDefaults(UserDefaults(suiteName: "group.app")!, suiteName: "group.app")
```

Observed defaults show on the Storage page (as `user_defaults` /
`user_defaults:<suite>`), where you can edit, delete and clear keys; writes
and deletes made by the app are reported as they happen.

```swift
DevConnect.keychainReporter.reportWrite("token")   // values always show as ***
DevConnect.keychainReporter.reportRead("token")
DevConnect.keychainReporter.reportDelete("token")

let realm = StorageReporter(storageType: "realm")  // any other store, manually
realm.reportWrite("user:1", value: ["name": "Ann"])

DevConnect.reportStorageOperation(storageType: "custom", key: "k", value: 1, operation: "write")
```

Make any other key-value store editable from the desktop:

```swift
struct MyStore: StorageAdapter {
    func all() throws -> [String: Any] { … }
    func set(_ key: String, value: Any?) throws { … }
    func remove(_ key: String) throws { … }
    func clear() throws { … }
}
DevConnect.registerStorage("my_store", adapter: MyStore())
```

Values of `secure_storage`, `keychain` and `encrypted_storage` stores are
always sent as `***`.

## Database

```swift
DevConnect.registerDatabase(name: "app.sqlite", path: databaseURL.path)
```

The Database page lists the file's tables (columns, row counts) and runs
SQL on it: the first statement runs, at most 1,000 rows come back
(`truncated` past that). Works with any SQLite file, including Core Data's
SQLite store and GRDB/SQLite.swift databases.

## Performance and memory leaks

With `performanceMonitor` on (the default) the Performance page gets FPS
every 2 s (CADisplayLink), and memory footprint (the figure Xcode's gauge
shows) and process CPU every 5 s. Report your own:

```swift
DevConnect.reportPerformanceMetric("startup_time", value: 840, label: "Cold start (ms)")
DevConnect.reportPerformanceMetric("image_decode", value: 12.5, label: "Decode (ms)")  // shown as custom

DevConnect.reportMemoryLeak(leakType: "undisposed_timer", severity: "warning",
                            objectName: "FeedViewController", detail: "Timer still scheduled after deinit")
```

`leakType`: `undisposed_controller`, `undisposed_stream`, `undisposed_timer`,
`undisposed_animation_controller`, `widget_leak`, `growing_collection`,
`custom`. `severity`: `info`, `warning`, `critical`.

## Layout inspector

The Layout page captures the key window: a screenshot (one pixel per point)
and the UIView tree with frames in window points, class names,
accessibility identifiers and labels, and the text of labels, buttons and
text views. SwiftUI content shows as its hosting views. Secure text entry
never leaves the device: its text reads `••••` and its area is painted
over in the screenshot.

## Desktop commands

| Command | iOS |
|---|---|
| Open URL | Opens a URL with one of the app's own schemes (`CFBundleURLTypes`), or an `http(s)` link as a universal link (never in Safari). |
| Reload / hot restart | Not supported on native iOS: answered `unsupported`. |
| Dev menu | Not supported: answered `unsupported`. |

Every command is answered (`client:command_ack`, a result, or
`client:command_rejected` with the reason), so the desktop can tell what
happened.

## Production safety

`enabled` defaults to `DevConnect.isDebugBuild`, which is true only when
the SDK is compiled with `DEBUG` (Xcode's Debug configuration). In a Release
build `start` returns at once: no socket, no swizzling, no handlers, no
timers; every report call does nothing and registrations are only kept.
Don't pass
`enabled: true` in a build you ship: the SDK sends requests, headers and
bodies to the desktop.

## Development

From the repository root (the package manifest lives there so SwiftPM can
resolve the repo):

```sh
swift build
swift test                                                     # macOS: everything but UIKit
xcodebuild -scheme DevConnect -destination 'generic/platform=iOS Simulator' build
xcodebuild test -scheme DevConnect -destination 'platform=iOS Simulator,name=iPhone 17e'
```

## Links

- [Main Repository](https://github.com/ridelinktechs/devconnect-manage-kit)
- [Desktop App Download](https://github.com/ridelinktechs/devconnect-manage-kit/releases)
- [Full Documentation](https://github.com/ridelinktechs/devconnect-manage-kit#sdks)

## License

MIT — see [LICENSE](LICENSE).
