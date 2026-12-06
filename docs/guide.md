# DevConnect Manage Kit — Desktop guide

How to use the desktop app: every page, the mock server, breakpoints, the
database browser, the layout inspector, shortcuts and settings. To add DevConnect
to your app, start with your SDK's guide:
[Flutter](../client_sdks/devconnect_flutter/README.md) ·
[React Native](../client_sdks/devconnect-react-native/README.md) ·
[Android](../client_sdks/devconnect-android/README.md) ·
[iOS](../client_sdks/devconnect-ios/README.md).

- [Using the Desktop App](#using-the-desktop-app)
  - [Pages](#pages) · [State controls](#state-controls) · [Storage](#storage-history-and-live-store) · [Database](#database) · [Layout Inspector](#layout-inspector) · [Custom commands](#custom-commands)
  - [History](#history) · [Mock Server](#mock-server) · [Replay, edit & resend](#replay-edit--resend) · [Breakpoints](#breakpoints) · [Multi-Device](#multi-device)
  - [Keyboard shortcuts and command palette](#keyboard-shortcuts-and-command-palette) · [Settings](#settings)
- [Real Device Connection](#real-device-connection)
- [Troubleshooting](#troubleshooting)
- [Production Safety](#production-safety)
- [Architecture](#architecture)

## Using the Desktop App

### Overview

Open DevConnect, run your app with the SDK — data appears automatically. The sidebar shows all features, the bottom bar shows connected devices.

### Pages

Every page in the sidebar, top to bottom:

| Page         | What it shows                                                                   | Key actions                                                                                                    |
| ------------ | ------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------- |
| **All**      | One live timeline of every event: logs, requests, state, storage, display, async | Filter by type with the chips, search, click any event for its detail                                          |
| **Console**  | Logs with their level and tag                                                   | Filter by level (debug/info/warn/error), search, click a log to expand it                                      |
| **Network**  | HTTP requests and responses, other protocols, the Mock Audit and **Breakpoints** | Filter by method, source (App/Library/System) or status; click a request for headers, params, body and timing; replay, edit & resend, or make a mock from it |
| **State**    | Timeline of state changes, with **Controls**                                    | Click a change for its diff and previous/next state; snapshot, restore and dispatch from Controls             |
| **Storage**  | Every read, write and delete, and the live **Key-Value** store                  | Filter by operation and store; view a value as tree, JSON or TypeScript; edit keys in Key-Value               |
| **Database** | The app's SQLite databases and their tables                                     | Pick a table to preview it, run SQL, see the table's structure                                                 |
| **Perf**     | Live FPS, frame build time, CPU, memory and network charts                      | Hover for exact values, record or clear                                                                        |
| **Leaks**    | Memory leaks by severity (critical/warning/info)                                | Click a leak for its retained size, details and stack trace                                                    |
| **Bench**    | Benchmarks and their steps                                                      | Click one for each step's duration and share of the total                                                      |
| **Errors**   | Errors and crashes from JS and native code                                      | Filter by platform (JS/Native/Android/iOS); click one for its message, stack trace and details                |
| **Display**  | Values your app sends to watch: flags, the current user, anything               | Click one to see its value as a tree                                                                           |
| **Async**    | Sagas, thunks and background jobs                                               | See each start, resolve or reject with its duration; click one for details                                     |
| **Layout**   | The app's screen and element tree                                               | Capture, hover or click an element, inspect its bounds and props                                               |
| **Commands** | Commands your app registered                                                    | Pick one, add JSON arguments, **Run**, read the answer                                                         |
| **Mock**     | Mock HTTP rules, saved across restarts                                          | **Add rule**, **Save changes**, **Push all** to the device, import or export rules                            |
| **History**  | Sessions of apps that disconnected or reloaded, kept on disk                    | Click a session to browse what it sent; export, import or remove sessions                                      |
| **Settings** | Server, devices, appearance, data, guides                                       | Change the port, theme, language and which tabs show                                                           |

### Pages keep their place

Switching pages doesn't reset them. Each page keeps its selection, open detail panel, scroll position, search text, SQL query and layout capture. A page you're not looking at pauses, then catches up with everything that arrived as soon as you come back.

### State controls

**State → Controls** drives the app's state from the desktop:

- **Subscriptions** — pin a path such as `auth.user.name` to watch its live value.
- **Snapshots** — **Take snapshot** saves the whole state; **Restore** sends it back to the app, e.g. to replay a bug.
- **Dispatch action** — send an action as JSON, such as `{"type": "cart/CLEAR"}`; the change it makes shows up in the timeline.

The desktop says whether the app applied a command, refused it (for example an unpaired Wi-Fi device), or didn't answer (an older SDK).

The app opts in with a few lines: [Flutter](../client_sdks/devconnect_flutter/README.md#controls-from-the-desktop) · [React Native](../client_sdks/devconnect-react-native/README.md#controls-from-the-desktop) · [Android](../client_sdks/devconnect-android/README.md#controls-from-the-desktop) · [iOS](../client_sdks/devconnect-ios/README.md#state)

### Storage: history and live store

- **History** lists every read, write and delete. Click one to see its value as a tree, as JSON or as a TypeScript type.
- **Key-Value** shows each registered store as it is now. Add, edit or delete a key, or clear the whole store; the app answers with the store's new contents.

Setup: [Flutter](../client_sdks/devconnect_flutter/README.md#edit-from-the-desktop) · [React Native](../client_sdks/devconnect-react-native/README.md#edit-from-the-desktop) · [Android](../client_sdks/devconnect-android/README.md#edit-from-the-desktop) · [iOS](../client_sdks/devconnect-ios/README.md#edit-from-the-desktop)

### Database

1. Pick a table on the left. It opens with its first 50 rows; filter the list to find a table fast.
2. Write SQL in the editor and click **Run**, or press <kbd>⌘</kbd> <kbd>↵</kbd> (<kbd>Ctrl</kbd> <kbd>Enter</kbd> on Windows and Linux).
3. Read the result in the grid: each column's type, the primary key, `NULL` values set apart. The status bar shows the row count, the time taken and the database. Double-click a cell to copy it.
4. Switch to **Structure** for the table's columns, types, primary key and nullability.

Queries run in the app on the device, and a result stops at 1,000 rows. Setup: [Flutter](../client_sdks/devconnect_flutter/README.md#browse-from-the-desktop) · [React Native](../client_sdks/devconnect-react-native/README.md#browse-from-the-desktop) · [Android](../client_sdks/devconnect-android/README.md#browse-from-the-desktop) · [iOS](../client_sdks/devconnect-ios/README.md#browse-from-the-desktop)

### Layout Inspector

1. Open **Layout** and click **Capture**. The app sends its current screen and element tree.
2. Hover the screenshot to outline an element, click it to select it, or pick it in the **Element tree** (search it by name or value).
3. **Properties** shows the element's box (margin, padding, content), its position and size, and its props.
4. Zoom with the toolbar or the keyboard: <kbd>⌘</kbd> <kbd>+</kbd> and <kbd>⌘</kbd> <kbd>−</kbd>, <kbd>⌘</kbd> <kbd>0</kbd> actual size, <kbd>⌘</kbd> <kbd>1</kbd> fit, <kbd>⌘</kbd> <kbd>2</kbd> zoom to the selection (<kbd>Ctrl</kbd> instead of <kbd>⌘</kbd> on Windows and Linux). Hold <kbd>⌥</kbd> (<kbd>Alt</kbd>) while hovering to measure distances.

Password and secure-entry fields never leave the device as text. React Native needs a screenshot provider (`DevConnect.registerScreenshot`). Setup: [Flutter](../client_sdks/devconnect_flutter/README.md#layout-inspector) · [React Native](../client_sdks/devconnect-react-native/README.md#layout-inspector) · [Android](../client_sdks/devconnect-android/README.md#layout-inspector) · [iOS](../client_sdks/devconnect-ios/README.md#layout-inspector)

### Custom commands

Your app registers commands with `DevConnect.registerCommand(name, handler)`. Open **Commands**, pick one, add arguments as a JSON object if it takes any, and click **Run**. The app's answer appears below, with the commands you ran before it.

Setup: [Flutter](../client_sdks/devconnect_flutter/README.md#custom-commands) · [React Native](../client_sdks/devconnect-react-native/README.md#custom-commands) · [Android](../client_sdks/devconnect-android/README.md#custom-commands) · [iOS](../client_sdks/devconnect-ios/README.md#custom-commands)

### Display, Async, Leaks and Errors

These pages fill in from the SDK:

| Page        | Fills in from                                                                                   |
| ----------- | ----------------------------------------------------------------------------------------------- |
| **Display** | `DevConnect.display(name, …)`: any value you want to watch, with a short preview                |
| **Async**   | `DevConnect.reportAsyncOperation(…)`: the start, resolve or reject of a saga, thunk or job      |
| **Leaks**   | The SDK's leak detector, or your own `DevConnect.reportMemoryLeak(…)`                           |
| **Errors**  | Uncaught errors and crashes, which every SDK captures by default                                |

An error's detail has **Network**, **State** and **Logs around this time**: each opens that page on the same device at the last entry at or before the error (or the first one after it, if there is none before).

### History

When a device disconnects and doesn't come back within 15 seconds, its session moves to **History** with everything it sent: logs, requests, state changes, storage, errors, display values, async operations, benchmarks, performance samples, leaks, GraphQL/WebSocket/gRPC traffic and mock audits. Click a session to browse it.

- **Reloads.** A device that reconnects within 15 seconds counts as a reload. By default its data stays and Console and All Events show an `── App reloaded ──` marker. Turn on **Settings → Display & data → Clear data when an app reloads** to move the reloading app's data into History first and then clear only that device.
- **Kept on disk.** History survives restarts (up to 50 sessions / 200 MB, oldest dropped first) and is never pruned when a device reconnects — you remove sessions yourself.
- **Export and import.** Export a session (or the selected live device, from the bottom bar) as a `.devconnect.json` file and import it on another machine to browse the same events.

### Mock Server

Replace real network responses with mock data for testing edge cases without touching the backend. The desktop pushes rules down; the SDK intercepts matching requests before they hit the network and audits every hit back to the desktop.

**Creating a rule**

1. Open the **Mock** tab
2. Click **+ Add rule**
3. Fill in:
   - **Rule name** — human-readable label (e.g. `Get user 404`)
   - **Method** — GET / POST / PUT / PATCH / DELETE
   - **URL pattern** — a regex found anywhere in the URL (e.g. `/api/users/\d+`)
   - **Status** — HTTP status code; pick a preset (200, 404, 500, ...) or type one
   - **Delay (ms)** — wait before answering; pick a preset or type one
   - **Response headers** — one per line, `key: value`
   - **Response body** — raw string or JSON (**Format** tidies JSON)
4. Optional **Limits**:
   - **Only on device IDs** — comma-separated; empty means every device the rules are pushed to
   - **Expires at** — ISO-8601 timestamp; the rule is ignored past this time
5. Click **Save changes** (rules are kept across restarts), then **Push all** to send the rules to the device. The device pill in the toolbar shows `sending…`, then `live` once the app confirms it has them, the app's reason if it refused them (e.g. an unpaired Wi-Fi device), or `no answer` for an older SDK; **Clear device** takes them off again. To delete a rule, press and hold **Hold to delete**.

**Import, export and mocks from real responses**

- **Import / Export** in the toolbar saves all rules to a JSON file or loads them back (merge with or replace the current rules).
- In **Network**, a request's detail has **Create a mock from this response**: it copies the method, a URL pattern for that path, the status, headers and body into a new rule (switched off until you enable it).

**On the device**

No code changes needed. The SDK's `MockServerInterceptor` (already installed alongside `dio` / `axios` / `okHttp` interceptors) listens for `server:mock_rules_update` and caches the rule list in memory. When a matching request fires, the interceptor returns the mocked response immediately — the real network stack is never touched.

**Auditing**

Every intercepted request emits `client:mocked_request` back to the desktop. **Network → Mock Audit** shows:

- Method + URL pattern that matched
- HTTP status returned
- Rule name (looked up locally by `ruleId`)
- Timestamp

Click any row for the full entry detail.

**Example**

| Field      | Value                       |
| ---------- | --------------------------- |
| Name       | Get user 404                |
| Method     | GET                         |
| URL        | `/api/users/999$`           |
| Status     | 404                         |
| Body       | `{"error":"not found"}`     |
| Delay      | 500                         |

In the app, calling `GET /api/users/999` returns 404 instantly with the mock body — the desktop audit row appears the moment the SDK intercepts it.

### Replay, edit & resend

In a request's detail, **Replay** has the app send the request again exactly as it was (the SDK keeps the last 100 raw requests); it is disabled when the captured body is only a summary. **Edit & resend** opens the method, URL, headers and body for editing first. The resent request shows up in the list with a "Replay of …" link back to the original.

### Breakpoints

**Network → Breakpoints** pauses matching traffic on the device:

1. Add a rule: method (or any), a URL regex, and whether to stop at the **request**, the **response** or both. Rules are saved and pushed to every paired or local device.
2. When a request matches, it waits on the device and appears under **Paused**. Edit the method, URL, headers and body (or the response's status, headers and body), then **Continue**, **Continue with edits** or **Abort**.
3. A paused request continues unchanged after 60 seconds if you don't answer it.

### Toolbar Controls

Every list page has these controls in the toolbar:

- **Filter chips** — Click to filter (single-select for methods, multi-select for types)
- **Search** — Filter by text content
- **Auto-scroll** — Pin to newest entries (click to toggle)
- **Sort direction** — Newest first or oldest first
- **Clear** — Delete all entries (trash icon)

### Multi-Device

When multiple apps are connected, use the device selector in the bottom bar to filter by device or view "All Devices". Each chip shows the platform, device name, OS and whether the device is local, paired or not paired; the device you picked is selected again when it reconnects.

### Keyboard shortcuts and command palette

<kbd>Ctrl</kbd> replaces <kbd>⌘</kbd> on Windows and Linux.

| Keys | Does |
| ---- | ---- |
| <kbd>⌘</kbd> <kbd>K</kbd> | Command palette: fuzzy-search pages, actions and the latest logs, requests, errors and state changes; picking an event opens its page with that entry selected |
| <kbd>⌘</kbd> <kbd>1</kbd> … <kbd>⌘</kbd> <kbd>9</kbd> | Go to the 1st–9th page shown in the sidebar |
| <kbd>⌘</kbd> <kbd>F</kbd> | Focus the current page's search |
| <kbd>↑</kbd> <kbd>↓</kbd>, <kbd>Enter</kbd> | Move through a list and open the selected entry |
| <kbd>Esc</kbd> | Close the detail panel |

The sidebar tooltips and **Settings → Guides** list them too.

### Settings

- **Connection** — Start, stop or restart the WebSocket server and change its port (default: 9090); the **pairing code** for physical devices on Wi-Fi (copy or regenerate); your desktop's IP addresses (click to copy); one-click ADB reverse for Android over USB
- **Devices** — Connected devices, and every device that has connected before
- **Appearance** — Dark/light theme, language, auto-scroll, smooth scrolling, and **Tab Visibility** to hide tabs you don't need
- **Display & data** — Detail view defaults, how much data to keep, whether a reload clears an app's data, what All Events shows
- **Guides** — Setup snippets for each platform, with this desktop's address filled in, and tips


## Real Device Connection

### Auto-detect (default)

The SDK looks for the desktop in this order:

1. The host it connected to last time, if it is still the same desktop (checked by machine id)
2. The desktop's UDP beacon on the local network (a beacon from the cached desktop wins)
3. `localhost` (iOS simulator, macOS, Android over `adb reverse`), `10.0.2.2` (Android emulator), `10.0.3.2` (Genymotion)
4. A scan of the device's own Wi-Fi subnet; a host counts only if it answers as DevConnect

When the desktop goes away, the SDK retries with backoff (1 s up to 30 s) and runs a full discovery at most once a minute, never while the app is in the background.

### Manual IP

Check your desktop IP in **Settings** page (click to copy), then:

```dart
await DevConnect.init(appName: 'MyApp', host: '192.168.1.5');
```

An explicit host is never replaced by discovery.

### Android USB

In the desktop's **Settings → Connection**, click **Run ADB Reverse**.

Or manually: `adb reverse tcp:9090 tcp:9090`

### Pairing over Wi-Fi

Simulators, emulators and USB (`adb reverse`) talk to the desktop over loopback and are trusted. A physical device on Wi-Fi could reach any machine that answers on port 9090, so it should prove it found *your* desktop: copy the **pairing code** from **Settings → Connection** and pass it to the SDK.

```dart
await DevConnect.initAndRunApp(appName: 'MyApp', pairingCode: 'K7QM-2PXA', runApp: () => runApp(const MyApp()));   // Flutter
```

```typescript
await DevConnect.init({ appName: "MyApp", pairingCode: "K7QM-2PXA" }); // React Native
```

```kotlin
DevConnect.installForApp(context = this, appName = "MyApp", enabled = BuildConfig.DEBUG, pairingCode = "K7QM-2PXA") // Android
```

```swift
DevConnect.start(appName: "MyApp", pairingCode: "K7QM-2PXA") // iOS
```

The desktop answers the app's random challenge with an HMAC of the code; the app sends nothing until the answer checks out. Without a code, a Wi-Fi session still shows logs and requests, but Authorization/Cookie headers are masked, desktop commands (SQL, storage edits, mocks, replay, breakpoints, deep links…) are refused, and the desktop shows a banner with the code to add. **Regenerate** in Settings invalidates the old code.


## Troubleshooting

### The app doesn't show up

- **Run a debug build.** Every SDK switches itself off in release builds ([Production Safety](#production-safety)).
- **Check the desktop's server.** The All Events header shows its port and the connected devices; **Settings → Connection** starts or restarts it.
- **Same network.** A phone on Wi-Fi has to reach the desktop's network. Guest and office networks often keep devices apart; connect over USB or pass the desktop's IP as `host` ([Manual IP](#manual-ip)).
- **Firewall.** Allow DevConnect to accept incoming connections when macOS or Windows asks, or open TCP port 9090 on the desktop.
- **Android over USB.** `adb reverse` ends when the cable is unplugged; run it again or click **Run ADB Reverse** in **Settings → Connection**.
- **iPhone or iPad.** The app needs `NSLocalNetworkUsageDescription` in its `Info.plist`, and Local Network access must be on under **Settings → Privacy & Security → Local Network**. This applies to Flutter and React Native apps too.
- **Another port.** If you change the port in **Settings → Connection**, pass the same `port` to the SDK.

### Headers are masked or desktop commands are refused

The app is on Wi-Fi without the pairing code. Copy it from **Settings → Connection** and pass it as `pairingCode` ([Pairing over Wi-Fi](#pairing-over-wi-fi)). After **Regenerate**, every app needs the new code.

### Requests are missing from Network

The SDK records the HTTP clients it hooks. Check the Network section of your SDK's guide for the client you use: [Flutter](../client_sdks/devconnect_flutter/README.md#network), [React Native](../client_sdks/devconnect-react-native/README.md#network), [Android](../client_sdks/devconnect-android/README.md#network), [iOS](../client_sdks/devconnect-ios/README.md#network).

### macOS won't open the app

It isn't notarized yet. Open **System Settings → Privacy & Security** and click **Open Anyway**, or run `xattr -dr com.apple.quarantine /Applications/DevConnect.app`.

### Windows won't install the .msix

Trust its certificate once ([First launch](../README.md#first-launch)), or use the portable `.zip`.


## Production Safety

All SDKs are **disabled by default in production builds** — zero runtime overhead.

| SDK          | Guard               | Behavior in production                             |
| ------------ | ------------------- | -------------------------------------------------- |
| Flutter      | `kDebugMode`        | Returns immediately, no WebSocket, no interceptors (only `allowInRelease: true` overrides it) |
| React Native | `__DEV__`           | Creates dummy instance, all methods are no-ops     |
| Android      | `BuildConfig.DEBUG` | Returns immediately, nothing initialized; interceptors pass traffic straight through |
| iOS          | `DEBUG`             | `start` returns immediately: no socket, no swizzling, no handlers |

You can also manually disable:

```dart
DevConnect.init(appName: 'MyApp', enabled: false);  // Flutter
```

```typescript
DevConnect.init({ appName: "MyApp", enabled: false }); // React Native
```

```kotlin
DevConnect.init(context = this, appName = "MyApp", enabled = false)  // Android
```

```swift
DevConnect.start(appName: "MyApp", enabled: false)  // iOS
```

**No need to remove SDK code for release builds.** The compiler strips dead code paths automatically.


## Architecture

- **Desktop**: Flutter Desktop (macOS/Windows/Linux) + Riverpod + go_router + Freezed
- **Protocol**: JSON over WebSocket (default port 9090). Version 2 adds capabilities in the hello/handshake, an HMAC pairing proof, a heartbeat (`server:ping` / `client:pong`), acked chunks for large messages, and command acknowledgements correlated by id; old SDKs and desktops keep working
- **SDKs**: Flutter (pub.dev), React Native (npm), Android (Maven Central — AAR), iOS (Swift Package Manager, from this repository)
