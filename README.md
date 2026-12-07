<div align="center">

<img src="macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_256.png" width="96" alt="DevConnect Manage Kit">

# DevConnect Manage Kit

### One desktop debugger for Flutter, React Native, Android and iOS apps

Logs, network, state, storage, databases, layout, performance and a mock server, live from your app, in one place. Free and open source.

[![Platform](https://img.shields.io/badge/desktop-macOS%20%7C%20Windows%20%7C%20Linux-blue)](https://github.com/ridelinktechs/devconnect-manage-kit/releases)
[![Flutter](https://img.shields.io/badge/Flutter-SDK-02569B?logo=flutter)](client_sdks/devconnect_flutter/README.md)
[![React Native](https://img.shields.io/badge/React%20Native-SDK-61DAFB?logo=react)](client_sdks/devconnect-react-native/README.md)
[![Android](https://img.shields.io/badge/Android-SDK-3DDC84?logo=android)](client_sdks/devconnect-android/README.md)
[![iOS](https://img.shields.io/badge/iOS-SDK-000000?logo=apple)](client_sdks/devconnect-ios/README.md)
[![License](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)

[Download](#download) · [Get started](#get-started) · [What's inside](#whats-inside) · [How it compares](#how-it-compares) · [Desktop guide](docs/guide.md) · [Support](#support)

</div>

---

<!-- DEMO_VIDEO: to play the video inline, drag docs/demo/devconnect-tutorial.mp4 into a GitHub issue or PR and put the user-attachments URL it gives alone on a line here, in place of this poster. -->
<p align="center">
  <a href="https://cdn.jsdelivr.net/gh/ridelinktechs/devconnect-manage-kit@main/docs/demo/devconnect-tutorial.mp4"><img src="docs/demo/devconnect-tutorial-poster.png" width="800" alt="Watch the 2-minute tour of DevConnect Manage Kit"></a>
</p>

---

## Download

<!-- Point these links at the new files on every desktop release. -->
<p align="center">
  <a href="https://github.com/ridelinktechs/devconnect-manage-kit/releases/download/v1.2.0/DevConnectManageTool-macOS-v1.2.0-arm64.dmg"><img src="docs/download/mac-apple-chip.svg" width="216" alt="Download for Mac with Apple chip"></a>
  <a href="https://github.com/ridelinktechs/devconnect-manage-kit/releases/download/v1.2.0/DevConnectManageTool-macOS-v1.2.0-x86_64.dmg"><img src="docs/download/mac-intel-chip.svg" width="216" alt="Download for Mac with Intel chip"></a>
  <br>
  <a href="https://github.com/ridelinktechs/devconnect-manage-kit/releases/download/v1.2.0/DevConnectManageTool-Windows-v1.2.0.msix"><img src="docs/download/windows-installer.svg" width="216" alt="Download the Windows installer"></a>
  <a href="https://github.com/ridelinktechs/devconnect-manage-kit/releases/download/v1.2.0/DevConnectManageTool-Windows-v1.2.0.zip"><img src="docs/download/windows-portable.svg" width="216" alt="Download the portable Windows app"></a>
  <br>
  <a href="https://github.com/ridelinktechs/devconnect-manage-kit/releases/download/v1.2.0/DevConnectManageTool-Linux-v1.2.0-x64.tar.gz"><img src="docs/download/linux-x64.svg" width="216" alt="Download for Linux x64"></a>
</p>

<p align="center"><sub>Version 1.2.0, for macOS 12 or later, 64-bit Windows 10 or later and 64-bit Linux. <a href="https://github.com/ridelinktechs/devconnect-manage-kit/releases">Release notes and older versions</a></sub></p>

- **Which Mac do you have?** Open the Apple menu and choose **About This Mac**. _Chip: Apple M1_ (or M2, M3 and later) means Apple chip; _Processor: … Intel_ means Intel chip. The [Universal .dmg](https://github.com/ridelinktechs/devconnect-manage-kit/releases/download/v1.2.0/DevConnectManageTool-macOS-v1.2.0-universal.dmg) runs on both but is larger.
- **Windows:** the installer (`.msix`) adds DevConnect to the Start menu; the portable `.zip` runs from any folder without installing.
- **Linux** (x64): unpack the `.tar.gz` and run `devconnect_manage_tool` next to its `lib` and `data` folders. It needs GTK 3 (`libgtk-3-0`).
- **The Mac app without a disk image:** [Apple chip](https://github.com/ridelinktechs/devconnect-manage-kit/releases/download/v1.2.0/DevConnectManageTool-macOS-v1.2.0-arm64-app.zip), [Intel chip](https://github.com/ridelinktechs/devconnect-manage-kit/releases/download/v1.2.0/DevConnectManageTool-macOS-v1.2.0-x86_64-app.zip) or [Universal](https://github.com/ridelinktechs/devconnect-manage-kit/releases/download/v1.2.0/DevConnectManageTool-macOS-v1.2.0-universal-app.zip) `.zip`.

### First launch

- **macOS** blocks the app the first time because it isn't notarized yet. Open **System Settings → Privacy & Security** and click **Open Anyway**, or run `xattr -dr com.apple.quarantine /Applications/DevConnect.app`.
- **Windows:** the installer is signed with a self-signed test certificate, so trust it once before installing: right-click the `.msix` → Properties → Digital Signatures → Details → View Certificate → Install Certificate → Local Machine → Trusted People. The portable `.zip` needs none of this.

---

## Get started

1. **Install the desktop app** for macOS or Windows from [Download](#download).
2. **Add the SDK to your app.** Each guide covers installing, the first lines to write and everything the SDK can send:

   | Your app | Package | Guide |
   | --- | --- | --- |
   | Flutter | [![pub](https://img.shields.io/pub/v/devconnect_manage_kit?label=pub.dev)](https://pub.dev/packages/devconnect_manage_kit) `devconnect_manage_kit` | [Flutter SDK](client_sdks/devconnect_flutter/README.md#install) |
   | React Native | [![npm](https://img.shields.io/npm/v/devconnect-manage-kit?label=npm)](https://www.npmjs.com/package/devconnect-manage-kit) `devconnect-manage-kit` | [React Native SDK](client_sdks/devconnect-react-native/README.md#install) |
   | Android (Kotlin, Java) | [![Maven Central](https://img.shields.io/maven-central/v/io.github.buivietphi/devconnect-android?label=Maven%20Central)](https://central.sonatype.com/artifact/io.github.buivietphi/devconnect-android) `io.github.buivietphi:devconnect-android` | [Android SDK](client_sdks/devconnect-android/README.md#install) |
   | iOS (Swift, Objective-C) | ![SwiftPM and CocoaPods](https://img.shields.io/badge/SwiftPM%20%7C%20CocoaPods-1.0.0-F05138?logo=swift&logoColor=white) `DevConnect` | [iOS SDK](client_sdks/devconnect-ios/README.md#install) |

3. **Run your app.** It finds the desktop on its own and its events start showing. Simulators, emulators and USB connect as they are; give a phone on Wi-Fi the desktop's pairing code too, or its credentials stay masked and desktop commands are refused ([how](docs/guide.md#pairing-over-wi-fi)). App not showing up? See [Troubleshooting](docs/guide.md#troubleshooting).

Every SDK switches itself off in release builds, so the code can stay in your app ([Production safety](docs/guide.md#production-safety)).

Your app's data goes straight to the desktop over your network or USB and stays on your computer: there is no account and no cloud service. The desktop itself goes online only to check for new versions of the app and the SDKs, and to download its fonts.

---

## What's inside

**See what your app does**

- **All Events**: every log, request, state change, storage write and error in one live timeline.
- **Console**: logs with their level, tag and metadata; filter and search them.
- **Network**: requests with headers, bodies and timing; copy as cURL or export HAR. GraphQL, WebSocket and gRPC too.
- **State**: each action with its diff, for Redux, MobX, Zustand, Jotai, XState, BLoC, Riverpod, GetX, Provider, ViewModel, StateFlow and more.
- **Storage** and **Database**: every read and write, the live key-value store, and your SQLite tables with a SQL editor.
- **Errors**: JS, Dart and native errors and crashes with their stack traces.

**Look inside a screen**

- **Layout**: capture the app's screen, then inspect each element's box, position and props.
- **Display** and **Async**: values your app sends to watch, and sagas, thunks and background jobs with their timing.

**Measure it**

- **Performance**: FPS, frame time, CPU and memory, live.
- **Leaks**: undisposed controllers, timers and streams, and collections that keep growing, by severity.
- **Bench**: time app startup and key flows, step by step.

**Change what it does**

- **Mock**: answer the app's requests with your own responses, no backend change; every hit is audited.
- **Breakpoints, replay, edit & resend**: pause a request or its response on the device, edit it, send it again.
- **State controls**: take a snapshot, restore it, dispatch actions.
- **Commands**: run your app's own commands from the desktop.

**Keep track**

- **History**: sessions of apps that disconnected or reloaded, kept across restarts; export and import them.
- **Several devices**: watch every connected app together or one at a time, and hide one without disconnecting it.
- <kbd>⌘</kbd> <kbd>K</kbd> command palette, keyboard shortcuts, dark and light themes.

| All Events | Network |
| --- | --- |
| ![All Events: the live timeline with a state change open](docs/screenshots/all-events.png) | ![Network: a request's response as a tree](docs/screenshots/network-detail.png) |
| **State** | **Storage** |
| ![State: an action's diff](docs/screenshots/state-detail.png) | ![Storage: every read and write, in order](docs/screenshots/storage.png) |
| **Database** | **Errors** |
| ![Database: a SQL query and its rows](docs/screenshots/database.png) | ![Errors: a crash with its stack trace](docs/screenshots/errors.png) |
| **Layout** | **Display** |
| ![Layout: an element's box and props on the captured screen](docs/screenshots/layout-inspector.png) | ![Display: the feature flags the app sent, as a tree](docs/screenshots/display.png) |
| **Performance** | **Leaks** |
| ![Performance: FPS, frame time, CPU and memory](docs/screenshots/performance.png) | ![Leaks: a collection that keeps growing, with its retained size](docs/screenshots/memory-leaks.png) |
| **Bench** | **Mock** |
| ![Bench: app startup, step by step](docs/screenshots/benchmark.png) | ![Mock: a rule answering the app's requests](docs/screenshots/mock-server.png) |

How each page works, the mock server, breakpoints, shortcuts and settings: **[Desktop guide](docs/guide.md)**.

---

## How it compares

Reactotron and React Native DevTools debug React Native apps, Flutter DevTools debugs Flutter apps, and Flipper, which covered several platforms, is archived. DevConnect Manage Kit is one desktop app for all four platforms.

|   | **DevConnect** | Reactotron | Flipper | Flutter DevTools | React Native DevTools |
| --- | :---: | :---: | :---: | :---: | :---: |
| Apps it debugs | Flutter, React Native, Android, iOS | React Native | Android, iOS, React Native before 0.74 | Flutter | React Native |
| Network inspector | ✅ | ✅ | ✅ | ✅ | ✅ RN 0.83+ |
| Mock responses | ✅ | ❌ | ⚠️ Android | ❌ | ❌ |
| Breakpoints, replay, edit & resend | ✅ | ❌ | ❌ | ❌ | ❌ |
| State timeline with diffs | ✅ | ✅ Redux, MobX | ✅ | ⚠️ extensions | ⚠️ components |
| Snapshot, restore, dispatch | ✅ | ✅ | ❌ | ❌ | ❌ |
| Errors and native crashes | ✅ | ⚠️ JS only | ⚠️ plugin | ⚠️ logs only | ⚠️ JS only |
| Storage view and edit | ✅ | ✅ | ✅ | ⚠️ extension | ❌ |
| Database browser with SQL | ✅ | ❌ | ✅ | ⚠️ Drift extension | ❌ |
| Layout inspector | ✅ | ❌ | ✅ | ✅ | ✅ |
| Performance and memory leaks | ✅ | ❌ | ⚠️ LeakCanary plugin | ✅ | ✅ RN 0.83+ |
| Custom commands | ✅ | ✅ | ❌ | ❌ | ❌ |
| Several devices at once | ✅ | ✅ | ✅ | ❌ | ⚠️ |
| Finds the app with no setup | ✅ | ❌ | ⚠️ | ⚠️ | ✅ via Metro |
| Maintained | ✅ | ✅ | ❌ archived | ✅ | ✅ |

> Looking for a _Reactotron alternative_, a _Flipper replacement_, a _React Native debugger_, a _Flutter debugging tool_ or an _Android and iOS network inspector_? This is it.

---

## Build from source

```bash
git clone https://github.com/ridelinktechs/devconnect-manage-kit.git
cd devconnect-manage-kit
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter build macos --release   # macOS: build/macos/Build/Products/Release/DevConnect.app
flutter build windows --release # Windows
flutter build linux --release   # Linux (needs clang cmake ninja-build pkg-config libgtk-3-dev)
```

---

## Contributing

DevConnect Manage Kit is open source under the [MIT License](LICENSE), and contributions are welcome: fork the repository, make your change on a branch and open a pull request. [CONTRIBUTING.md](CONTRIBUTING.md) covers the development setup and guidelines, and everyone taking part follows the [Code of Conduct](CODE_OF_CONDUCT.md).

## Support

DevConnect Manage Kit is free. If it saves you debugging time, you can support its development:

[![GitHub Sponsors](https://img.shields.io/badge/GitHub-Sponsor-EA4AAA?logo=github&logoColor=white)](https://github.com/sponsors/ridelinktechs)
[![Ko-fi](https://img.shields.io/badge/Ko--fi-Support-FF5E5B?logo=ko-fi&logoColor=white)](https://ko-fi.com/buivietphi)
[![PayPal](https://img.shields.io/badge/PayPal-Donate-0070BA?logo=paypal&logoColor=white)](https://paypal.me/buivietphi)

## License

MIT. Everything in this repository, the desktop app and every SDK, is free for any use, including commercial. See [LICENSE](LICENSE).
