# DevConnect Manage Kit — iOS SDK

[![SwiftPM and CocoaPods](https://img.shields.io/badge/SwiftPM%20%7C%20CocoaPods-1.0.0-F05138?logo=swift&logoColor=white)](#install)
[![iOS](https://img.shields.io/badge/iOS-14%2B-000000?logo=apple)](https://developer.apple.com)
[![License: MIT](https://img.shields.io/badge/license-MIT-green)](https://github.com/ridelinktechs/devconnect-manage-kit/blob/main/LICENSE)
[![Desktop app](https://img.shields.io/badge/desktop%20app-macOS%20%7C%20Windows-1b57b0)](https://github.com/ridelinktechs/devconnect-manage-kit#download)

Debug your iOS app (Swift or Objective-C, UIKit or SwiftUI) with [DevConnect Manage Kit](https://github.com/ridelinktechs/devconnect-manage-kit): logs, network, state, storage, databases, crashes, performance and the layout inspector, live in one desktop app. No third-party dependencies.

![Layout: an element's box and props on the captured screen](https://raw.githubusercontent.com/ridelinktechs/devconnect-manage-kit/main/docs/screenshots/layout-inspector.png)

- [Requirements](#requirements)
- [Install](#install)
- [Quick start](#quick-start)
- [Configuration](#configuration)
- [Connecting](#connecting)
- [Features](#features): [Network](#network) · [Mock server](#mock-server) · [WebSocket](#websocket) · [GraphQL](#graphql) · [gRPC](#grpc) · [Logs](#logs) · [State](#state) · [Storage](#storage) · [Database](#database) · [Errors and crashes](#errors-and-crashes) · [Performance](#performance) · [Memory leaks](#memory-leaks) · [Benchmark](#benchmark) · [Display](#display) · [Async operations](#async-operations) · [Custom commands](#custom-commands) · [Layout inspector](#layout-inspector) · [Desktop commands](#desktop-commands)
- [Production safety](#production-safety)
- [Troubleshooting](#troubleshooting)
- [Development](#development)
- [Links](#links)

## Requirements

| Requirement | Minimum |
| --- | --- |
| iOS | 14 with Swift Package Manager, 15 with CocoaPods |
| Xcode | 15 (Swift 5.9) |
| Dependencies | None |

> [!IMPORTANT]
> **On a device**, add these to your app. The Simulator needs none of them.
>
> | Key or entitlement | Why |
> | --- | --- |
> | `NSLocalNetworkUsageDescription` (Info.plist) | iOS 14+ asks the user before an app talks to the local network (discovery and the connection itself) and shows this text. |
> | `com.apple.developer.networking.multicast` (entitlement) | Receives the desktop's UDP broadcast beacon. Apple grants it on request; without it the SDK falls back to scanning the Wi-Fi network, or pass `host`. |
> | `NSAppTransportSecurity` → `NSAllowsLocalNetworking = YES` (Info.plist) | The desktop speaks plain `ws://` and `http://` on your LAN. Add it to your Debug Info.plist if App Transport Security blocks the connection. |

## Install

### Swift Package Manager

In Xcode, choose **File → Add Package Dependencies…**, enter the repository
URL, set **Dependency Rule** to **Branch** `main` (or **Commit**, below) and
add the **DevConnect** library to your app target:

```text
https://github.com/ridelinktechs/devconnect-manage-kit
```

In a `Package.swift`:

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

To pin release 1.0.0 instead of following `main`, choose **Commit** as the
dependency rule in Xcode, or use the commit its tag points to:

```swift
.package(url: "https://github.com/ridelinktechs/devconnect-manage-kit",
         revision: "6152a33c983c8f8f119bbda447b1a17270959b09"),   // ios-1.0.0
```

> [!IMPORTANT]
> The SDK shares its repository with the desktop app, whose releases use the
> repository's version tags (`v1.1.0`…) and hold no `Package.swift`. Xcode's
> default rule, **Up to Next Major Version**, picks one of them and fails to
> resolve the package, so use **Branch** or **Commit**. iOS releases are
> tagged `ios-<version>`, which Swift Package Manager doesn't read as
> versions.

### CocoaPods

```ruby
# Podfile
target 'MyApp' do
  pod 'DevConnect', :git => 'https://github.com/ridelinktechs/devconnect-manage-kit.git', :tag => 'ios-1.0.0'
end
```

Then run `pod install` and open the `.xcworkspace`. The pod is named
`DevConnect` and imported as `import DevConnect`, as with Swift Package
Manager.

> [!NOTE]
> The CocoaPods trunk takes no new pods any more, so DevConnect installs
> straight from this repository with `:git` and `:tag`. The pod needs iOS 15
> or later.

> [!TIP]
> To leave the SDK out of Release builds entirely, add
> `:configurations => ['Debug']` to the `pod` line and wrap
> `import DevConnect` and its calls in `#if DEBUG`. Without that, the SDK
> stays linked but does nothing in Release ([Production safety](#production-safety)).

## Quick start

Start the SDK when the app launches, then run the app on the Simulator with
the desktop app open: its logs and requests show up. Call `start` once,
early, on the main thread. In a build compiled without `DEBUG` it does
nothing ([Production safety](#production-safety)).

### UIKit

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

### SwiftUI

```swift
import DevConnect

@main
struct MyApp: App {
    init() {
        DevConnect.start(appName: "MyApp")
        DevConnect.enableNetworkCapture()
    }

    var body: some Scene { WindowGroup { ContentView() } }
}
```

### Objective-C

The API is Swift. In an Objective-C app, add one Swift file that starts the
SDK and call it from your app delegate:

```swift
// DevConnectBridge.swift
import DevConnect

@objc public final class DevConnectBridge: NSObject {
    @objc public static func start() {
        DevConnect.start(appName: "MyApp")
        DevConnect.enableNetworkCapture()
    }
}
```

```objectivec
// AppDelegate.m
#import "MyApp-Swift.h"   // Xcode's generated header: <your module name>-Swift.h

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    [DevConnectBridge start];
    return YES;
}
```

Network capture covers `NSURLSession` as well, since it works on the session
configurations.

## Configuration

```swift
DevConnect.start(
    appName: "MyApp",                  // default: CFBundleDisplayName, else CFBundleName
    appVersion: "1.2.0",               // default: CFBundleShortVersionString; CFBundleVersion is sent as versionCode
    host: nil,                         // default nil: the Simulator uses this Mac, a device discovers the desktop; "192.168.1.5" = that desktop, never replaced
    port: 9090,                        // default 9090
    pairingCode: "K7QM-2PXA",          // default nil: the code from the desktop's Settings → Connection, needed over Wi-Fi
    enabled: DevConnect.isDebugBuild,  // default: true only in builds compiled with DEBUG
    options: DevConnectOptions(
        captureStdio: false,           // default false: also send print() / NSLog output to the Console page
        performanceMonitor: true,      // default true: FPS, memory footprint, CPU
        crashReporting: true,          // default true: uncaught exceptions and fatal signals, reported on the next launch
        maxBodyBytes: 256 * 1024,      // default 256 KB: captured text bodies are cut past this
        breakpointTimeoutMs: 60_000    // default 60 s: a held request goes on unmodified after this
    )
)

DevConnect.stop()       // disconnect and stop the monitors
DevConnect.isStarted    // started and enabled (connected or still trying)
DevConnect.sdkVersion   // "1.0.0"
```

## Connecting

- **Simulator.** The SDK connects to `127.0.0.1`: a local, trusted session.
  Nothing to set up.
- **Device.** Unless you pass `host`, the SDK finds the desktop itself: the
  desktop it used last (if it still answers with the same machine id), else
  the desktop's UDP beacon (port 41234), else a scan of the Wi-Fi /24 that
  only accepts hosts answering as DevConnect. A device needs the keys in
  [Requirements](#requirements).
- **An explicit `host`** is used as given and never replaced by discovery.

A failed attempt is retried after 1 s, 2 s, 4 s … up to 30 s; a full
discovery runs at most once a minute and never while the app is in the
background.

### Pairing over Wi-Fi

```swift
DevConnect.start(appName: "MyApp", pairingCode: "K7QM-2PXA")
```

Pass the code shown in the desktop's **Settings → Connection** as
`pairingCode` (case and spaces don't matter). The desktop must then prove it
knows the code (an HMAC of a fresh nonce) before the SDK sends anything: a
desktop that can't is disconnected and skipped until the app restarts, with
one `DevConnect: <host> failed the pairing check` line in the Xcode console.

> [!IMPORTANT]
> A device on Wi-Fi without the pairing code still sends its logs and
> traffic, but with credentials masked, and every desktop command is refused
> ([Trust and masked data](#trust-and-masked-data)).

### Trust and masked data

Without a pairing code a Wi-Fi session is **not paired**: it still gets your
logs and traffic, but credential headers (`Authorization`,
`Proxy-Authorization`, `Cookie`, `Set-Cookie`, `X-Api-Key`, `X-Auth-Token`)
are sent as `[REDACTED]` and every desktop command (storage edits, mocks,
breakpoints, replay, open URL…) is refused.

## Features

### Network

```swift
DevConnect.enableNetworkCapture()
// Captures URLSession.shared and every session made afterwards from
// URLSessionConfiguration.default or .ephemeral (Alamofire's default session too,
// if it's created after this call).

let configuration = MyFactory.makeConfiguration()
DevConnect.installNetworkCapture(in: configuration)   // any other configuration
```

Call both after `start`. Each request shows on the **Network** page with its
timings, headers and bodies: text up to `maxBodyBytes` (then cut, marked
`bodyTruncated`), binary up to 1 MB as a `data:` URL (images show as
pictures), larger binary as `<N bytes>`.

> [!NOTE]
> Not captured: upload tasks (`uploadTask`, `upload(for:from:)`), background
> sessions, and WebSocket and stream tasks.

#### How capture works

Captured requests go out through a session DevConnect makes from a copy of
your session's configuration, without the capture: your cookie store, cache,
credential storage, proxy and other settings apply as they would without
DevConnect, and authentication challenges (certificate pinning, client
certificates, credentials) are still answered by your session's delegate.
Each configuration gets its own connections, so a certificate one session's
delegate accepts isn't trusted for another. Sessions made from one
configuration object, or from a copy of it (like `session.configuration`),
share its forwarding session; call `installNetworkCapture(in:)` on a copy
you change to give it its own. A forwarding session lasts as long as the
app.

#### Replay, edit and resend

**Replay** a request, or **edit & resend** it, from the desktop. The SDK keeps
the last 100 requests as the app sent them (real headers and body bytes), so
a replay is exact even when the desktop only saw a cut body.

#### Breakpoints

In paired or local sessions, breakpoints hold matching requests before they
go out and/or before their response reaches the app; edit the method, URL,
headers, body or status, then continue or abort. A request not resumed
within `breakpointTimeoutMs` goes on unmodified.

#### Throttling

**Throttle** adds latency or takes the app offline: requests then fail as
they would without a network.

### Mock server

Rules you save in the desktop's **Mock** page (method, URL regex, optional
header regexes, device scope, expiry) answer matching requests with a status,
headers, body and delay, without a backend change; each one is listed in
**Mock Audit**. Rules apply to the requests DevConnect captures (see
[Network](#network)).

### WebSocket

> [!NOTE]
> The iOS SDK doesn't capture WebSocket traffic yet: `URLSessionWebSocketTask`
> and stream tasks are left alone, so **Network → Protocols** shows no frames
> from an iOS app.

### GraphQL

GraphQL requests over `URLSession` show on the **Network** page like any
other request, with their bodies.

> [!NOTE]
> **Network → Protocols**, which lists GraphQL operations by name, isn't fed
> by the iOS SDK yet.

### gRPC

> [!NOTE]
> Not available in the iOS SDK yet. gRPC Swift calls don't go through
> `URLSession`, so they don't show on the **Network** page either.

### Logs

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
**Console** page, while still showing in Xcode.

### State

```swift
DevConnect.reportStateChange(stateManager: "store", action: "login",
                             previousState: ["user": NSNull()], nextState: ["user": "ann"])
```

Each change shows on the **State** page with its diff.

#### Controls from the desktop

To drive the state from the desktop's **State → Controls**:

```swift
DevConnect.onStateRestore = { state in store.replace(with: state) }   // "Restore" a snapshot
DevConnect.onDispatch = { action in store.dispatch(action) }          // "Dispatch" an action
```

Both handlers run on the main thread; the desktop is told the command was
applied (or that the app has no handler).

### Storage

#### UserDefaults

```swift
DevConnect.observeUserDefaults()                                   // UserDefaults.standard
DevConnect.observeUserDefaults(UserDefaults(suiteName: "group.app")!, suiteName: "group.app")
```

Observed defaults show on the **Storage** page (as `user_defaults` /
`user_defaults:<suite>`): writes and deletes made by the app are reported as
they happen, and on **Key-Value** you can edit, delete and clear keys.

#### Keychain

```swift
DevConnect.keychainReporter.reportWrite("token")   // values always show as ***
DevConnect.keychainReporter.reportRead("token")
DevConnect.keychainReporter.reportDelete("token")
```

#### Other stores

Report any other store by hand:

```swift
let realm = StorageReporter(storageType: "realm")
realm.reportRead("user:1", value: ["name": "Ann"])
realm.reportWrite("user:1", value: ["name": "Ann"])
realm.reportDelete("user:1")
realm.reportClear()

DevConnect.reportStorageOperation(storageType: "custom", key: "k", value: 1, operation: "write")
```

#### Edit from the desktop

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

> [!NOTE]
> Values of `secure_storage`, `keychain` and `encrypted_storage` stores are
> always sent as `***`.

### Database

#### Browse from the desktop

```swift
DevConnect.registerDatabase(name: "app.sqlite", path: databaseURL.path)
```

The **Database** page lists the file's tables (columns, row counts) and runs
SQL on it: the first statement runs, at most 1,000 rows come back
(`truncated` past that). Works with any SQLite file, including Core Data's
SQLite store and GRDB / SQLite.swift databases.

### Errors and crashes

```swift
do { try save() } catch { DevConnect.reportError(error, metadata: ["screen": "Settings"]) }
```

With `crashReporting` on (the default), uncaught Objective-C exceptions and
fatal signals (`SIGSEGV`, `SIGABRT`, `SIGBUS`, `SIGILL`, `SIGFPE`, `SIGTRAP`,
which is how Swift runtime errors end, and `SIGSYS`) are written to a file
as the app dies (async-signal-safe), then the handlers that were installed
before (Crashlytics, Sentry…) run as usual. The next time the app connects,
each recorded crash shows on the **Errors** page. Signal crashes carry raw
return addresses; symbolicate them with `atos` and the build's dSYM.

> [!TIP]
> Xcode's debugger catches a crash before the SDK does. To see one on the
> desktop, launch the app from the Home Screen, make it crash, then open it
> again.

### Performance

With `performanceMonitor` on (the default) the **Performance** page gets FPS
every 2 s (CADisplayLink), and memory footprint (the figure Xcode's gauge
shows) and process CPU every 5 s. Report your own:

```swift
DevConnect.reportPerformanceMetric("startup_time", value: 840, label: "Cold start (ms)")
DevConnect.reportPerformanceMetric("image_decode", value: 12.5, label: "Decode (ms)")  // shown as custom
```

### Memory leaks

```swift
DevConnect.reportMemoryLeak(leakType: "undisposed_timer", severity: "warning",
                            objectName: "FeedViewController", detail: "Timer still scheduled after deinit")
```

| Parameter | Values |
| --- | --- |
| `leakType` | `undisposed_controller`, `undisposed_stream`, `undisposed_timer`, `undisposed_animation_controller`, `widget_leak`, `growing_collection`, `custom` |
| `severity` | `info`, `warning`, `critical` |

> [!NOTE]
> The iOS SDK has no automatic leak detector: the **Leaks** page shows the
> leaks you report.

### Benchmark

```swift
DevConnect.benchmarkStart("Checkout")
DevConnect.benchmarkStep("Checkout", "Validated cart")
DevConnect.benchmarkStep("Checkout")                                   // "step 2"
DevConnect.benchmarkStop("Checkout")                                   // sends the run with its steps
```

> [!NOTE]
> The iOS SDK doesn't time app startup by itself; time it with a benchmark
> started in `application(_:didFinishLaunchingWithOptions:)`.

### Display

```swift
DevConnect.display("Cart", value: ["items": 3, "total": 42.5], preview: "3 items")
```

Any value you want to watch shows on the **Display** page, with its preview
in the list.

### Async operations

```swift
DevConnect.reportAsyncOperation(operationType: "background_job", description: "Sync",
                                status: "start")                       // then "resolve" / "reject"
```

### Custom commands

```swift
DevConnect.registerCommand("clearCache") { args in
    ImageCache.shared.removeAll()
    return ["cleared": true]          // shown as the result; a thrown error shows as the error
}
```

The handler runs on the main thread with the arguments typed on the desktop's
**Commands** page. Registered commands are listed there as soon as the app
connects.

### Layout inspector

**Layout → Capture** gets the key window: a screenshot (one pixel per point)
and the UIView tree with frames in window points, class names,
accessibility identifiers and labels, and the text of labels, buttons and
text views. SwiftUI content shows as its hosting views.

> [!NOTE]
> Secure text entry never leaves the device: its text reads `••••` and its
> area is painted over in the screenshot.

### Desktop commands

| Command | iOS |
| --- | --- |
| Open URL | Opens a URL with one of the app's own schemes (`CFBundleURLTypes`), or an `http(s)` link as a universal link (never in Safari). |
| Reload / hot restart | Not supported on native iOS: answered `unsupported`. |
| Dev menu | Not supported: answered `unsupported`. |

#### How commands are answered

Every command is answered (`client:command_ack`, a result, or
`client:command_rejected` with the reason), so the desktop can tell what
happened.

## Production safety

`enabled` defaults to `DevConnect.isDebugBuild`, which is true only when
the SDK is compiled with `DEBUG` (Xcode's Debug configuration). In a Release
build `start` returns at once: no socket, no swizzling, no handlers, no
timers; every report call does nothing and registrations are only kept.

```swift
DevConnect.start(appName: "MyApp", enabled: false)   // off, whatever the build
```

> [!WARNING]
> Don't turn DevConnect on in a build you ship: it sends requests, headers
> and bodies to the desktop. Never pass `enabled: true` there.

## Troubleshooting

- **Nothing reaches the desktop.** Run the Debug configuration; in Release
  `start` does nothing. Check that the desktop's server is running: its All
  Events header shows the port.
- **The Simulator connects but a device doesn't.** Add
  `NSLocalNetworkUsageDescription` ([Requirements](#requirements)) and allow
  the prompt, or turn the app on under **Settings → Privacy & Security →
  Local Network**. Keep the device on the desktop's Wi-Fi and let DevConnect
  through the desktop's firewall (TCP 9090). If discovery still finds
  nothing, pass `host`.
- **The Xcode console reports an App Transport Security error.** Add
  `NSAllowsLocalNetworking` to your Debug Info.plist.
- **`DevConnect: <host> failed the pairing check`.** The code doesn't match
  the desktop's, for example after **Regenerate**. Copy it again from
  **Settings → Connection**; the SDK retries that desktop only after the app
  restarts.
- **Headers show `[REDACTED]` and desktop commands are refused.** The device
  is on Wi-Fi without `pairingCode` ([Trust and masked data](#trust-and-masked-data)).
- **Requests are missing.** Call `enableNetworkCapture()` after `start` and
  before the session is created; give other configurations
  `installNetworkCapture(in:)`. Upload tasks, background sessions and
  WebSocket or stream tasks aren't captured.
- **A crash doesn't show.** Xcode's debugger stops the app before the crash
  handler runs. Launch the app from the Home Screen, make it crash, then open
  it again so the SDK reports the crash when it connects.
- **`pod install` can't find `DevConnect`.** Install it with `:git` and
  `:tag` as in [CocoaPods](#cocoapods); it isn't on the CocoaPods trunk.
- **Xcode can't resolve the package**, or reports no `Package.swift`. Its
  Dependency Rule is on a version, which picks the desktop app's tags: set it
  to **Branch** `main` or **Commit** ([Swift Package Manager](#swift-package-manager)).

## Development

From the repository root (the package manifest lives there so Swift Package
Manager can resolve the repository):

```sh
swift build
swift test                                                     # macOS: everything but UIKit
xcodebuild -scheme DevConnect -destination 'generic/platform=iOS Simulator' build
xcodebuild test -scheme DevConnect -destination 'platform=iOS Simulator,name=iPhone 17e'
```

## Links

- [Download the desktop app](https://github.com/ridelinktechs/devconnect-manage-kit#download)
- [Desktop guide](https://github.com/ridelinktechs/devconnect-manage-kit/blob/main/docs/guide.md)
- [Changelog](https://github.com/ridelinktechs/devconnect-manage-kit/blob/main/client_sdks/devconnect-ios/CHANGELOG.md)
- [Source code](https://github.com/ridelinktechs/devconnect-manage-kit/tree/main/client_sdks/devconnect-ios)
- [Report an issue](https://github.com/ridelinktechs/devconnect-manage-kit/issues)

## License

MIT. See [LICENSE](https://github.com/ridelinktechs/devconnect-manage-kit/blob/main/LICENSE).
