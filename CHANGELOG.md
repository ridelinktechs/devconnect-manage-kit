# Changelog

The desktop app. The SDKs have their own changelogs:
[Flutter](client_sdks/devconnect_flutter/CHANGELOG.md) ·
[React Native](client_sdks/devconnect-react-native/CHANGELOG.md) ·
[Android](client_sdks/devconnect-android/CHANGELOG.md) ·
[iOS](client_sdks/devconnect-ios/CHANGELOG.md).

## 1.2.0 (2026-12-07)

### What's new

- **iOS setup in the app** — the Quick Start box has an iOS tab with the
  Swift Package Manager line and the CocoaPods line, and the Guides have an
  iOS card with the same steps. The pairing code is filled in for you.
- **The tips popover scrolls** — every SDK is listed, the newest release is
  compared with the version the app reports, and the window is small enough
  to read it all.
- **Several devices** — a device can be hidden from the aggregated views,
  and each event row and header says which app and device it came from.
- **A localised app** — the shell, the pages, the guides and the settings
  are translated into English, French, Japanese, Vietnamese and Chinese.
- **A faster list** — the JSON viewer is virtualised, so a large body
  scrolls without dropping frames, and the row you're reading stays in view.

### Fixes

- The Jump to latest pill reaches the newest entry in one click.
- The All Events and Network details fit a 900 px window, in every language.
- The state and error lists show entries that arrive while the page is open.
- The sidebar keeps a fold you made by hand, and the window buttons stay on
  Linux.
- The shell's shader errors are logged instead of printed.

## 1.1.0 (2026-11-20)

### What's new

- **Layout Inspector** — capture the app's screen and element tree; hover
  or click an element for its bounds, padding and props. Zoom with ⌘+ / ⌘−
  / ⌘0, measure with ⌥.
- **Commands** — the commands your app registers are listed; add JSON
  arguments, **Run** one and read the answer.
- **Display and Async** — values your app sends to watch (flags, the current
  user, anything), and sagas, thunks and background jobs with each start,
  resolve or reject and its duration.
- **State controls** — take a snapshot of the app's state, restore it, or
  dispatch an action, from the State page.
- **Storage editing** — the live key-value store of every registered storage:
  edit, delete or clear keys from the desktop.
- **Database** — browse the app's SQLite tables, preview rows, see a table's
  structure and run SQL in an editor with a result grid.
- **Mock server** — a rule editor (add, save, **Push all** to the device),
  rules limited to some devices or with an expiry, and a Mock Audit tab
  showing which requests a rule answered.
- **Device tools** — from the bottom bar: open a deep link in the app, or
  open the React Native dev menu. In Network: simulate a slow or offline
  network, and replay any request from the app.
- **SDK version tips** — each connected app's SDK version next to the latest
  release, with what to update.
- **Pages keep their place** — switching pages keeps each page's selection,
  open detail and scroll.
- **JSON viewer** — search, syntax highlighting, wrapped long lines and
  steady scrolling through large bodies.

### Fixes

- History keeps the sessions of devices that disconnect.
- The network detail panel no longer breaks when a request's URL changes its
  tabs.
- Closing the deep link dialog no longer breaks the window.

### Companion SDKs

`devconnect-manage-kit@1.1.0` (React Native),
`devconnect_manage_kit 1.1.1` (Flutter),
`io.github.buivietphi:devconnect-android:1.2.0` (Android).
