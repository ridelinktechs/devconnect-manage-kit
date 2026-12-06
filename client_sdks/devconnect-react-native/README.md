# DevConnect Manage Kit — React Native SDK

[![npm](https://img.shields.io/npm/v/devconnect-manage-kit)](https://www.npmjs.com/package/devconnect-manage-kit)
[![React Native](https://img.shields.io/badge/React%20Native-Expo%20%7C%20bare-61DAFB?logo=react)](https://reactnative.dev)
[![License: MIT](https://img.shields.io/badge/license-MIT-green)](https://github.com/ridelinktechs/devconnect-manage-kit/blob/main/LICENSE)
[![Desktop app](https://img.shields.io/badge/desktop%20app-macOS%20%7C%20Windows-1b57b0)](https://github.com/ridelinktechs/devconnect-manage-kit#download)

Debug your React Native app (Expo or bare) with [DevConnect Manage Kit](https://github.com/ridelinktechs/devconnect-manage-kit): logs, network, state, storage, databases, crashes, performance and the layout inspector, live in one desktop app. One `init` call captures fetch, XHR and the console.

![State: an action's diff](https://raw.githubusercontent.com/ridelinktechs/devconnect-manage-kit/main/docs/screenshots/state-detail.png)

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
| React Native | None pinned: the peer dependency is `"react-native": "*"` and the SDK checks no version at runtime |
| Expo or bare | Either: the package is JavaScript only, with nothing to link |
| JavaScript engine | Hermes or JSC |
| TypeScript | Types included |

> [!IMPORTANT]
> **iPhone and iPad on Wi-Fi:** add `NSLocalNetworkUsageDescription` to
> Info.plist and allow the prompt. iOS 14+ asks before an app talks to the
> local network, and without that permission the app can't reach the
> desktop. The Simulator doesn't need it.

Optional packages the SDK uses when your app has them:

| Package | What it adds |
| --- | --- |
| `@react-native-async-storage/async-storage` or `react-native-mmkv` | The same device id on every launch (otherwise the desktop sees a new device each time). AsyncStorage also remembers the last desktop for a day. |
| `react-native-udp` | Hears the desktop's UDP beacon on Wi-Fi |
| `@react-native-community/netinfo` | The device's own subnet for the Wi-Fi scan (without it, the scan uses the subnet of Metro's host) |
| `react-native-device-info` | The device's name in the desktop, and its battery level in **Perf** (`expo-battery` gives the battery too) |
| `react-native-fs` | Lets `uploadSourceMap` read a `mapPath` |

## Install

### npm or yarn

```sh
npm install devconnect-manage-kit
# or
yarn add devconnect-manage-kit
```

### Expo

```sh
npx expo install devconnect-manage-kit
```

Either way the package brings in nothing else: it has no dependencies and
no native code, so there's no `pod install`, no config plugin and no native
rebuild.

## Quick start

```typescript
// At the top of your entry file (index.js), before the app registers
import { DevConnect } from "devconnect-manage-kit";

DevConnect.init({ appName: "MyApp" }); // no await needed: fetch, XHR and console capture start now
```

Run the app in a simulator or emulator with the desktop app open: its
requests, console logs, errors and performance show up in the desktop.

## Configuration

```typescript
DevConnect.init({
  appName: "MyApp",            // required: the app's name in the desktop
  appVersion: "1.0.0",         // default "1.0.0"
  versionCode: "42",           // default none: build number, sent with appVersion
  host: "192.168.1.5",         // default auto-detect (undefined or "auto"); a host you set is never replaced
  port: 9090,                  // default 9090: the desktop's port
  auto: true,                  // default true: discovery when no host is set; false connects to host, or localhost
  pairingCode: "K7QM-2PXA",    // default none: physical device over Wi-Fi, see Pairing over Wi-Fi
  enabled: __DEV__,            // default __DEV__: false does nothing at all, as in production
  autoInterceptFetch: true,    // default __DEV__: capture every fetch request
  autoInterceptXHR: true,      // default __DEV__: capture every XHR request
  autoInterceptConsole: true,  // default __DEV__: capture console.log/warn/error
  autoPerformance: true,       // default true: see Performance
  autoMemoryLeak: true,        // default true: see Memory leaks
  autoBenchmark: true,         // default true: see Benchmark
  autoError: true,             // default true: see Errors and crashes
  maxBodyBytes: 262144,        // default 262144 (256 KB): captured text bodies are cut past this
  breakpointTimeoutMs: 60000,  // default 60000: a request held at a breakpoint goes on after this
});
```

Turn off the automatic capture you'd rather do by hand:

```typescript
DevConnect.init({
  appName: "MyApp",
  autoInterceptFetch: false,   // report requests yourself with reportNetworkStart / reportNetworkComplete
  autoInterceptXHR: false,     // XHR capture off (axios included)
  autoInterceptConsole: false, // log with DevConnect.log / warn / error instead
});
```

## Connecting

- **iOS Simulator, Android emulator**: nothing to set up. The app finds the
  desktop on `localhost` / `10.0.2.2`.
- **Android device over USB**: forward the port each time you connect the
  cable, or click **Run ADB Reverse** in the desktop's
  **Settings → Connection**. The device then reaches the desktop on
  `localhost`:

  ```sh
  adb reverse tcp:9090 tcp:9090
  ```

- **Physical device over Wi-Fi**: the app looks for the desktop on Metro's
  host, then listens for the desktop's UDP beacon (when the optional
  [`react-native-udp`](https://github.com/tradle/react-native-udp) is
  installed), then scans the device's own /24 subnet. Only a host that
  answers as DevConnect is taken, and discovery runs at most once a minute
  (never in the background); in between, reconnects retry the last desktop
  with a growing delay (1 s up to 30 s).
- **A host you set**: `host: "192.168.1.5"` connects there, and discovery
  never replaces it.

`DevConnect.isConnected()` is true once the handshake with the desktop is
done. `DevConnect.disconnect()` closes the connection for good (no reconnecting
until the app reloads) and removes the fetch, XHR and console capture.

> [!IMPORTANT]
> **Physical device on Wi-Fi:** pass the desktop's pairing code (below), or
> the desktop can't run commands on the app and sees credential headers
> masked.

### Pairing over Wi-Fi

The desktop shows a pairing code in **Settings → Connection**. Pass it to
`init`:

```typescript
DevConnect.init({ appName: "MyApp", pairingCode: "K7QM-2PXA" });
```

On connecting, the desktop proves it knows the code (an HMAC of a fresh
challenge) before the app sends it anything: logs, requests, state. A
desktop that fails the check is closed and skipped, and the app logs
`DevConnect: <host> failed the pairing check` (a wrong or regenerated
code). The code is trimmed and upper-cased.

### Trust and masked data

| Connection | Trust | Desktop commands | Credential headers |
| --- | --- | --- | --- |
| Simulator, emulator, `adb reverse` (localhost) | Local | allowed | shown |
| Wi-Fi with the right `pairingCode` | Paired | allowed | shown |
| Wi-Fi without `pairingCode` | Not paired | refused (`not_paired`) | `[REDACTED]` |

On an unpaired connection the app refuses every desktop command (storage
edits, SQL, deep links, mocks, breakpoints, replays…) and masks the
`Authorization`, `Proxy-Authorization`, `Cookie`, `Set-Cookie`,
`X-Api-Key` and `X-Auth-Token` headers of captured requests. Always,
whatever the connection: password fields (`secureTextEntry`) show as
`••••` in **Layout**, and encrypted storage values as `***`.

## Features

### Network

Auto-captured: fetch, XHR, axios, ky, superagent, apisauce, Apollo, urql, TanStack Query, SWR, RTK Query.

Each request shows in **Network**. Text bodies are sent up to
`maxBodyBytes` (256 KB) and marked truncated past it; images up to 1 MB
are shown, other binaries as `<N bytes>`.

#### axios

Axios needs no setup: the XHR capture sees each request as axios sends it
(params included). `setupAxiosInterceptor` only adds Firebase / OAuth2
tags to the log, and reports the requests itself when `autoInterceptXHR`
is off:

```typescript
import { setupAxiosInterceptor } from "devconnect-manage-kit";
setupAxiosInterceptor(axios);
```

#### Other transports

For a transport that doesn't go through fetch or XHR, or with
`autoInterceptFetch` / `autoInterceptXHR` off, report each request yourself.
The second call, with the same `requestId`, completes it:

```typescript
const startTime = Date.now();
DevConnect.reportNetworkStart({ requestId: "req-1", method: "GET", url });
// ...
DevConnect.reportNetworkComplete({
  requestId: "req-1",
  method: "GET",
  url,
  statusCode: 200,
  startTime,
  responseBody, // a failed request passes error: "..." instead
});
```

#### Replay, edit and resend

**Replay** in a request's detail sends it again from the app, exactly as
it went out the first time (the last 100 requests are kept, with their
original headers and body). **Edit & resend** sends the method, URL,
headers and body you edited. The new request shows in **Network** with a
link to the original. A request whose body the desktop only has as a
summary (a multipart upload, a binary body, a cut text) can be replayed
as-is only while the app still has it.

#### Breakpoints

Rules in **Network → Breakpoints** (method, URL pattern, request and/or
response) pause matching `fetch` and XHR requests: the request, or the
response before the app sees it, waits in the desktop, where you
**Continue**, continue with edits (method, URL, headers, body; status,
headers, body) or **Abort** (the app gets the error
`Aborted by DevConnect breakpoint`). After `breakpointTimeoutMs` (60 s)
it goes on unchanged. Binary bodies can't be edited and pass through as
they are. Breakpoints only apply on a Local or Paired connection.

### Mock server

Rules you save in **Mock** reach the app when you click **Push all**, and
apply right away, with no setup call (`installMockServerInterceptor()` is
now a no-op kept for older code). A matching `fetch` or `XMLHttpRequest`
(axios included) gets the mocked response without touching the network,
after the desktop's latency throttle (offline fails it like a dead
network). It still shows in **Network**, with an
`x-devconnect-mock: <ruleId>` response header, and in
**Network → Mock Audit**.

> [!NOTE]
> An XHR expecting a `blob` or `arraybuffer` response always goes to the
> network.

### WebSocket

```typescript
import { installWebSocketInterceptor } from "devconnect-manage-kit";

const uninstall = installWebSocketInterceptor(); // once, early
```

Sockets created after this call show in **Network → Protocols**: the open,
every sent/received frame (binary frames as `<binary N bytes>`) and one
close per connection, carrying the error if there was one. Every
constructor argument (including React Native's `headers` option) reaches
the real socket. DevConnect's own connection is never captured.

### GraphQL

With Apollo Client, put `devConnectApolloLink()` in front of the HTTP link:

```typescript
import { ApolloClient, ApolloLink, HttpLink, InMemoryCache } from "@apollo/client";
import { devConnectApolloLink } from "devconnect-manage-kit";

const client = new ApolloClient({
  cache: new InMemoryCache(),
  link: ApolloLink.from([
    devConnectApolloLink(),
    new HttpLink({ uri: "https://api.example.com/graphql" }),
  ]),
});
```

Each operation shows in **Network → Protocols** with its variables,
latency and outcome: data, GraphQL errors or the transport error. Works
with Apollo Client 3 and 4. For Apollo's cache, see
[TanStack Query and Apollo caches](#tanstack-query-and-apollo-caches).

### gRPC

> [!NOTE]
> The React Native SDK doesn't capture gRPC calls. Requests a gRPC-Web
> client makes over fetch or XHR show in **Network** as ordinary requests.

### Logs

Auto-captured: console.log, console.debug, console.info, console.warn, console.error, console.trace.

```typescript
DevConnect.log("User logged in");
DevConnect.debug("Debug info", "Auth");
DevConnect.warn("Warning");
DevConnect.error("Error", "Tag", stackTrace);
```

Each takes an optional tag and, last, an optional metadata object shown
with the entry. For a fixed tag, use a tagged logger:

```typescript
import { DevConnect, DevConnectLogger } from "devconnect-manage-kit";

const auth = DevConnect.logger("Auth"); // log, debug, warn, error
auth.log("Token refreshed", { expiresIn: 3600 });

const payments = new DevConnectLogger("Payments"); // debug, info, warn, error
payments.error("Charge failed", error.stack, { orderId });
```

The logging libraries below send their entries to **Console** too; each
entry's tag names the library it came from.

#### react-native-logs

```typescript
import { consoleTransport, logger } from "react-native-logs";
import { devConnectTransport } from "devconnect-manage-kit";

const log = logger.createLogger({ transport: [consoleTransport, devConnectTransport] });
```

#### loglevel

```typescript
import log from "loglevel";
import { patchLoglevel } from "devconnect-manage-kit";

patchLoglevel(log); // once
```

#### Any other logger

For a logger that is a plain object of functions, use the copy
`wrapLogger` returns:

```typescript
import { wrapLogger } from "devconnect-manage-kit";

const myLog = wrapLogger(myLogger, "MyLogger");
```

`wrapLogger` reports calls to `trace`, `debug`, `verbose`, `log`, `info`,
`warn`, `warning`, `error`, `fatal` and `critical`, tagged with the name
you give; other properties are copied as they are.

#### pino

React Native gets pino's browser build, which ignores a destination
stream, so hand the transport a write function:

```typescript
import pino from "pino";
import { pinoDevConnectTransport } from "devconnect-manage-kit";

const toDevConnect = pinoDevConnectTransport();
const logger = pino({ browser: { write: (o) => toDevConnect.write(JSON.stringify(o)) } });
```

#### bunyan

```typescript
import bunyan from "bunyan";
import { bunyanDevConnectStream } from "devconnect-manage-kit";

const logger = bunyan.createLogger({ name: "app", streams: [{ stream: bunyanDevConnectStream() }] });
```

#### winston

winston 3 takes stream transports, so wrap the transport in a
`winston-transport` class:

```typescript
import winston from "winston";
import Transport from "winston-transport";
import { winstonDevConnectTransport } from "devconnect-manage-kit";

class DevConnectWinston extends Transport {
  log(info: any, callback: () => void) {
    winstonDevConnectTransport.log(info, callback);
  }
}

const logger = winston.createLogger({ transports: [new DevConnectWinston()] });
```

### State

Supports: Redux, Redux Toolkit, MobX, Zustand, Jotai, Valtio, XState, and
the TanStack Query and Apollo caches. Changes show in **State**.

#### Redux and Redux Toolkit

```typescript
// Redux Toolkit
import { configureStore } from "@reduxjs/toolkit";
import { devConnectReduxMiddleware } from "devconnect-manage-kit";

const store = configureStore({
  reducer: rootReducer,
  middleware: (getDefault) =>
    __DEV__ ? getDefault().concat(devConnectReduxMiddleware) : getDefault(),
});
```

With plain Redux, add it through `applyMiddleware(devConnectReduxMiddleware)`.

#### Zustand

```typescript
import { devConnectMiddleware } from "devconnect-manage-kit";

const counterStore = (set) => ({
  count: 0,
  increment: () => set((s) => ({ count: s.count + 1 })),
});

const useStore = create(
  __DEV__ ? devConnectMiddleware(counterStore, "CounterStore") : counterStore,
);
```

#### MobX

Actions with their arguments, and changes to observable objects and maps:

```typescript
import { spy } from "mobx";
import { setupMobxSpy } from "devconnect-manage-kit";

if (__DEV__) setupMobxSpy(spy);
```

#### Jotai

Each change of an atom in a store (`getDefaultStore()` when there's no
`<Provider>`):

```typescript
import { getDefaultStore } from "jotai";
import { watchAtom } from "devconnect-manage-kit";

if (__DEV__) watchAtom(getDefaultStore(), countAtom, "count"); // returns an unsubscribe function
```

Inside components instead, `devConnectAtomEffect(countAtom, "count")`
returns a read-only atom: read it with `useAtomValue` where the value is
used, and each new value is reported. Set
`countAtom.onMount = devConnectAtomOnMount(countAtom, "count")` to report
only when the atom is mounted and unmounted.

#### Valtio

The state at the start, then each change:

```typescript
import { proxy } from "valtio";
import { watchValtio } from "devconnect-manage-kit";

const state = proxy({ count: 0, user: null });
if (__DEV__) watchValtio(state, "AppState"); // { keys: ["count"] } reports only those top-level keys
```

`watchValtio` returns an unsubscribe function. If **Console** shows
`watchValtio: Could not resolve subscribe function`, pass valtio's own:
`watchValtio(state, "AppState", { subscribe })`.

#### XState

A v5 actor or a v4 service:

```typescript
import { createActor } from "xstate";
import { devConnectXStateService } from "devconnect-manage-kit";

const actor = createActor(checkoutMachine);
if (__DEV__) devConnectXStateService(actor, "Checkout");
actor.start();
```

Each transition shows with the state value and a diff of `context`.
`devConnectXStateInspector("Checkout")` is the listener alone, for
`onTransition` (v4) or `subscribe` (v5). XState v5 snapshots don't carry
the event, so on v5 the event shows as `unknown`.

#### TanStack Query and Apollo caches

Their requests already show in **Network** (and Apollo's operations in
**Network → Protocols**). These put their caches in **State**:

```typescript
import { setupApolloDevConnect, setupReactQueryDevConnect } from "devconnect-manage-kit";

if (__DEV__) {
  setupReactQueryDevConnect(queryClient); // options: { throttleMs, emitInitialSnapshot }
  setupApolloDevConnect(apolloClient); // options: { snapshotIntervalMs, maxSnapshotBytes, emitInitialSnapshot }
}
```

- **TanStack Query**: an entry per query key (`ReactQuery::["todos"]`) on each
  cache event, with the query's fetch status, staleness, observer count, data
  and error. At most one per key every `throttleMs` (250 ms; the last of a
  burst still goes out). `emitInitialSnapshot: true` also sends every cached
  query once at setup.
- **Apollo**: `cache.extract()` as an `@@snapshot` entry named `Apollo`, sent
  at setup and then whenever it changed, checked every `snapshotIntervalMs`
  (1000 ms; `0` stops checking) while the desktop is connected. Past
  `maxSnapshotBytes` (1 MB) only a preview is sent.

Each call returns a function that stops it.

#### Other state managers

```typescript
DevConnect.reportStateChange({
  stateManager: "cart",
  action: "addItem",
  previousState: { items: 1 },
  nextState: { items: 2 },
});
DevConnect.sendStateSnapshot("cart", cart); // a whole state object, shown as @@snapshot
```

#### Controls from the desktop

**State → Controls** watches state paths with no app code. Restoring a
snapshot and dispatching an action need the store wired:

```typescript
// Dispatch action: the desktop's action runs in this store
DevConnect.connectReduxStore(store);

// Restore: apply a snapshot sent from the desktop
DevConnect.onStateRestore((state) =>
  store.dispatch({ type: "RESTORE_STATE", payload: state }),
);
// root reducer
const rootReducer = (state, action) =>
  action.type === "RESTORE_STATE" ? action.payload : appReducer(state, action);
```

An action the store rejects, or a throw in the handler, shows in
**Console**.

### Storage

Supports: AsyncStorage, MMKV, Encrypted Storage and any other key-value
store. Each has 2 options: **auto** (wrap once, everything reported) or
**manual** (you control what gets reported). Choose per store. Reads,
writes and deletes show in **Storage**. WatermelonDB, SQLite and Realm are
under [Database](#database).

#### AsyncStorage

```typescript
// Option 1: Auto — patch once, all getItem/setItem/removeItem auto-reported
import { DevConnectAsyncStorage } from "devconnect-manage-kit";
DevConnectAsyncStorage.patchInPlace(AsyncStorage);
await AsyncStorage.setItem("token", "abc"); // auto-reported
await AsyncStorage.getItem("token"); // auto-reported

// Option 2: Manual — don't patch, report only what you want
import { DevConnectStorage } from "devconnect-manage-kit";
const storage = new DevConnectStorage("async_storage");
await AsyncStorage.setItem("token", "abc");
storage.reportWrite("token", "abc"); // only this gets reported
```

`DevConnectAsyncStorage.wrap(AsyncStorage)` returns a reporting copy
instead of patching; it also reports `mergeItem` and the `multi*` calls.
Use the copy in your code.

#### MMKV

```typescript
// Option 1: Auto — wrap() returns the reporting storage: use it from now on
import { DevConnectMMKV } from "devconnect-manage-kit";
storage = DevConnectMMKV.wrap(storage);
storage.set("token", "abc"); // auto-reported

// Option 2: Manual
import { DevConnectStorage } from "devconnect-manage-kit";
const mmkvReporter = new DevConnectStorage("mmkv");
storage.set("token", "abc");
mmkvReporter.reportWrite("token", "abc");
```

`DevConnectMMKV.wrap(storage, "user")` names the instance (it shows as
`mmkv:user`); `DevConnectMMKV.create(config, "user")` creates an MMKV
instance (v3 or v4) and wraps it.

#### Encrypted storage

```typescript
// Option 1: Auto (values masked as ***)
import { DevConnectEncryptedStorage } from "devconnect-manage-kit";
DevConnectEncryptedStorage.patchInPlace(EncryptedStorage);
await EncryptedStorage.setItem("token", "secret"); // auto-reported as ***

// Option 2: Manual — control what value is shown
import { DevConnectStorage } from "devconnect-manage-kit";
const encReporter = new DevConnectStorage("encrypted_storage");
await EncryptedStorage.setItem("token", "secret");
encReporter.reportWrite("token", "<hidden>"); // you choose what to show
```

#### Any other key-value store

```typescript
import { DevConnectStorage } from "devconnect-manage-kit";
const custom = new DevConnectStorage("my_custom_store");
custom.reportWrite("key", "value");
custom.reportRead("key", "value");
custom.reportDelete("key");
custom.reportClear();
```

#### Edit from the desktop

**Storage → Key-Value** lists, edits, deletes and clears AsyncStorage set
up with `DevConnectAsyncStorage.patchInPlace` or `wrap`, and MMKV set up
with `DevConnectMMKV.wrap` or `create` (option 1 above): those register
the store for editing. The manual reporters (option 2, `DevConnectStorage`)
only report, so an edit from the desktop gets `no_handler`. For those, and
for any other key-value store, register a `StorageAdapter`: `getAll`
returns every key and value, and `set`, `remove` and `clear` change the
store (each may return a promise):

```typescript
DevConnect.registerStorage("prefs", {
  getAll: () => prefs.getAll(),
  set: (key, value) => prefs.set(key, value),
  remove: (key) => prefs.delete(key),
  clear: () => prefs.clear(),
});
```

### Database

WatermelonDB, SQLite and Realm are reported by hand only: call the
reporter after each query or write. Their reads and writes show in
**Storage**, next to the key-value stores'.

#### WatermelonDB

```typescript
import { DevConnectWatermelon } from "devconnect-manage-kit";
const watermelon = new DevConnectWatermelon();

const posts = await postsCollection.query().fetch();
watermelon.reportQuery("Post", posts.length);

await database.write(async () => {
  await postsCollection.create((post) => {
    post.title = "Hello";
  });
});
watermelon.reportWrite("Post", { title: "Hello" });
```

#### SQLite

```typescript
import { DevConnectSQLite } from "devconnect-manage-kit";
const sqlite = new DevConnectSQLite();

const results = await db.executeSql("SELECT * FROM users");
sqlite.reportQuery("SELECT * FROM users", results[0].rows.raw());

await db.executeSql("INSERT INTO users (name) VALUES (?)", ["John"]);
sqlite.reportExecute("INSERT INTO users (name) VALUES (?)", { name: "John" });
```

#### Realm

```typescript
import { DevConnectRealm } from "devconnect-manage-kit";
const realm = new DevConnectRealm();

const users = realmInstance.objects("User");
realm.reportQuery("User", users.length);

realmInstance.write(() => {
  realmInstance.create("User", { name: "John" });
});
realm.reportWrite("User", { name: "John" });
```

#### Browse from the desktop

Let **Database** browse your SQLite tables and run SQL: pass a
`DatabaseQuery`, a function that runs one statement and returns its rows
(or a promise of them):

```typescript
// op-sqlite
DevConnect.registerDatabase("app.db", async (sql) => (await db.execute(sql)).rows);
// expo-sqlite
DevConnect.registerDatabase("app.db", (sql) => db.getAllAsync(sql));
```

Results are capped at 1000 rows.

### Errors and crashes

Uncaught JS errors and unhandled promise rejections are captured on their
own (`autoError`, on by default) through React Native's global error
handler and rejection tracking, and so is every `console.error` call. Each
shows in **Errors** with its stack trace.

With `autoError: false`, `startErrorMonitor()` starts the same capture when
you choose. Call it once: each call adds its handlers again, and every error
would then be reported twice.

#### Source maps

**Symbolicate**, on an error's stack trace, maps the JS frames back to your
source files. In a dev build the desktop asks the Metro that served the
bundle: nothing to set up. A release build that runs DevConnect
(`enabled: true`) has no Metro, so upload its bundle's source map:

```typescript
import { uploadSourceMap } from "devconnect-manage-kit";

const result = await uploadSourceMap({
  bundleName: "main",
  buildId: "1.4.0-42",
  mapContent, // the .map file's text, or mapPath: an absolute path, read with react-native-fs
});
if (!result.uploaded) console.warn(result.reason);
```

A map over 5 MB (`maxBytes`) isn't sent. The desktop tries the maps a device
uploaded on that device's errors, newest first.

### Performance

With `autoPerformance` (on by default) **Perf** fills in on its own: FPS,
jank frames, frame build time, memory, CPU, threads, battery and startup
time. FPS, frame time and CPU are the JS thread's; battery needs
`react-native-device-info` or `expo-battery`. Report your own metrics too:

```typescript
DevConnect.reportPerformanceMetric({
  metricType: "fps",
  value: 58.5,
  label: "JS Thread FPS",
});
```

To sample at other intervals, turn `autoPerformance` off and start the
monitor yourself (starting it while it runs does nothing):

```typescript
import { DevConnect, startPerformanceMonitor, stopPerformanceMonitor } from "devconnect-manage-kit";

DevConnect.init({ appName: "MyApp", autoPerformance: false });
startPerformanceMonitor({
  fpsInterval: 2000, // ms; these are the defaults
  memoryInterval: 5000,
  cpuInterval: 3000,
  systemInterval: 10000, // battery and threads
  jankThreshold: 32, // a frame slower than this (ms) is reported as jank
});
// later
stopPerformanceMonitor();
```

> [!NOTE]
> Memory readings here, and the heap-growth check in
> [Memory leaks](#memory-leaks), come from Hermes' heap stats, or from
> `performance.memory` where the engine has it.

### Memory leaks

The leak detector (`autoMemoryLeak`, on by default) reports to **Leaks**.
Watch a collection that shouldn't grow without bound, or report a leak
yourself:

```typescript
import { DevConnect, watchCollection } from "devconnect-manage-kit";

// Reported when it holds more than 500 items; call stop() to quit watching.
const stop = watchCollection("eventCache", () => cache.length, 500);

DevConnect.reportMemoryLeak({
  leakType: "undisposed_stream",
  severity: "warning", // info, warning or critical
  objectName: "CartSubscription",
  detail: "Listener not removed when CartScreen unmounts",
});
```

Every 10 s the detector looks for a JS heap that grew at each of its last
samples, by more than 20 MB in all, and counts live timers (it wraps
`setTimeout` and `setInterval`): over 50 is a warning, over 200 critical.
To tune it, turn `autoMemoryLeak` off and start it yourself:

```typescript
import { DevConnect, startMemoryLeakDetector, stopMemoryLeakDetector } from "devconnect-manage-kit";

DevConnect.init({ appName: "MyApp", autoMemoryLeak: false });
startMemoryLeakDetector({
  checkInterval: 10000, // ms; these are the defaults
  heapGrowthThreshold: 20, // MB of steady growth before a report
  maxSnapshots: 10, // heap samples compared
  trackTimers: true, // false leaves setTimeout and setInterval alone
});
// later: stops checking and restores the timer functions
stopMemoryLeakDetector();
```

### Benchmark

With `autoBenchmark` (on by default) **Bench** times the app's startup (JS
bundle loaded, first render, fully interactive) and each stay in the
background. Time your own flows step by step:

```typescript
DevConnect.benchmark("loadUserData");
await fetchUser();
DevConnect.benchmarkStep("loadUserData", "fetched user");
await fetchPosts();
DevConnect.benchmarkStop("loadUserData");
```

Or time a screen until it's laid out, or any async function:

```typescript
import { benchmarkAsync, benchmarkScreen } from "devconnect-manage-kit";

useEffect(() => benchmarkScreen("HomeScreen"), []);

const orders = await benchmarkAsync("loadOrders", () => api.getOrders());
```

`init` calls `setupAppBenchmark()` for the startup and background timings.
With `autoBenchmark: false` you can call it yourself, early (the startup
timing starts when it runs), and leave out a part:

```typescript
import { DevConnect, setupAppBenchmark } from "devconnect-manage-kit";

DevConnect.init({ appName: "MyApp", autoBenchmark: false });
setupAppBenchmark({ trackAppState: false }); // startup only; trackStartup: false for the opposite
```

### Display

Send any value to watch in **Display**; each call adds a snapshot:

```typescript
DevConnect.display("Feature Flags", {
  value: { newCheckout: true, wishlist: false },
  preview: "newCheckout on · wishlist off",
});
```

### Async operations

Redux Thunk actions are tracked by a middleware; wrap any other async work
with `trackAsync`. **Async** shows each with its duration and result:

```typescript
import { devConnectThunkTracker, trackAsync } from "devconnect-manage-kit";

const store = createStore(reducer, applyMiddleware(devConnectThunkTracker, thunk));

const user = await trackAsync("fetchUser", () => api.getUser(id));
```

Sagas or anything else: report the start, then the resolve or reject.

```typescript
DevConnect.reportAsyncOperation({
  operationType: "saga_call",
  description: "loadPromotions",
  status: "start",
  sagaName: "homeSaga",
});
// ...
DevConnect.reportAsyncOperation({
  operationType: "saga_call",
  description: "loadPromotions",
  status: "reject", // or "resolve", with a result
  duration: 487,
  sagaName: "homeSaga",
  error: "Request failed with status code 500",
});
```

### Custom commands

```typescript
DevConnect.registerCommand("clearCache", () => {
  AsyncStorage.clear();
  return { success: true };
});
```

Registered commands show up in **Commands**, where you run them with
optional JSON args and see what they return (async handlers are awaited;
a throw shows as the error).

### Layout inspector

**Layout** captures the current screen's component tree, with each
component's bounds, props and padding/margin (dev builds: it reads React
DevTools' hook). For the screenshot behind it, register a capture
function, e.g. with `react-native-view-shot`:

```typescript
import { captureScreen } from "react-native-view-shot";

DevConnect.registerScreenshot(() => captureScreen({ format: "png", result: "base64" }));
```

Without one, **Layout** draws the components' outlines only. Click **Capture**
whenever you want the current screen;
[the desktop guide](https://github.com/ridelinktechs/devconnect-manage-kit/blob/main/docs/guide.md#layout-inspector)
covers picking elements, zooming and measuring.

### Desktop commands

#### Reload

Since **1.0.6**, the desktop's **Reload app** (`server:reload` or
`server:hot_restart`) reloads the app's JS bundle: React Native has no
lighter restart, so both do the same. The default delegates to
`DevSettings.reload()` (the same path the dev menu's "Reload" option
uses). Register your own handler to wipe in-memory state first; if it
throws, the default reload still runs:

```typescript
import { DevSettings } from "react-native";
import { DevConnect } from "devconnect-manage-kit";

// Optional: wipe in-memory state before the reload, then trigger reload
DevConnect.registerReloadHandler(() => {
  store.dispatch({ type: "RESET" });
  DevSettings.reload("DevConnect reload");
});
```

> [!NOTE]
> Works in dev builds only: in production, reload does nothing.

#### Deep links, dev menu and network conditions

- **Open a deep link**: the app opens the URL with `Linking.openURL`, so
  its own link handling routes it. A failure comes back as the command's
  error.
- **Open the dev menu**: shows React Native's dev menu, or answers
  `unsupported` where there is none.
- **Network conditions**: adds latency to the app's requests, or fails
  them (**Offline**): every XHR (fetch included, since React Native's
  fetch runs on XHR) and mocked responses.

#### How commands are answered

Each command gets an answer carrying its id: its own result (a custom
command's return value, a store's contents, a layout capture, a query's
rows), an acknowledgement, or a refusal with a reason:

| Reason | When |
| --- | --- |
| `not_paired` | The connection isn't paired (Wi-Fi without `pairingCode`): every command is refused |
| `no_handler` | Nothing in the app handles it: no store passed to `connectReduxStore`, no `onStateRestore`, an unknown custom command, no storage registered |
| `unsupported` | This build can't do it: no dev menu, or no way to reload |
| `error: …` | The app's handler threw, or the URL couldn't be opened |

The desktop shows whether the app applied a command, refused it, or
didn't answer.

## Production safety

With `__DEV__` false, `DevConnect.init` does nothing: no socket, no host
detection, no timers, no capture (`enabled` defaults to `__DEV__`). Metro
bundler strips `__DEV__` blocks in production. `installWebSocketInterceptor()`
and `devConnectApolloLink()` do nothing then either: release builds keep
React Native's own WebSocket and an Apollo link that just passes
operations on.

```typescript
// Explicitly disable
DevConnect.init({ appName: "MyApp", enabled: false });
```

To run it in a release build anyway, for example to try
[source maps](#source-maps), pass `enabled: true` and turn on the capture
you want: `autoInterceptFetch`, `autoInterceptXHR` and
`autoInterceptConsole` default to `__DEV__`.

> [!WARNING]
> Don't turn DevConnect on in a build you ship: it sends requests, headers and bodies to the desktop.

## Troubleshooting

- **Nothing reaches the desktop.** Check that the desktop app is open and
  its server is running: **Settings → Connection** shows the port
  (default 9090); if you changed it, pass the same `port` to `init`. The
  computer's firewall must allow incoming connections on that port.
  `DevConnect.isConnected()` tells you whether the app got through. If you
  started the desktop after the app, the app looks again within about a
  minute; reload it to look right away. The desktop guide's
  [Real device connection](https://github.com/ridelinktechs/devconnect-manage-kit/blob/main/docs/guide.md#real-device-connection)
  has more.
- **The iOS Simulator doesn't connect.** It reaches a desktop on the same
  Mac at `localhost`, with nothing to set up. For a desktop on another
  computer, pass its IP as `host`.
- **The Android emulator doesn't connect.** It reaches the desktop through
  `10.0.2.2`, found on its own. Or run `adb reverse tcp:9090 tcp:9090` and
  the app uses `localhost`.
- **A device on USB doesn't connect.** Run `adb reverse tcp:9090 tcp:9090`
  each time you connect the cable, or click **Run ADB Reverse** in
  **Settings → Connection**.
- **A device on Wi-Fi doesn't connect.** Put it on the same Wi-Fi as the
  desktop. If discovery still doesn't find the desktop, pass its IP as
  `host` (**Settings → Connection** lists the IPs).
- **An iPhone or iPad on Wi-Fi doesn't connect.** Allow the Local Network
  prompt, which needs `NSLocalNetworkUsageDescription` (see
  [Requirements](#requirements)). If you said no, turn it back on in the
  device's **Settings → Privacy & Security → Local Network**.
- **`DevConnect: <host> failed the pairing check`.** The pairing code is
  wrong or was regenerated: copy it again from **Settings → Connection**.
  The app skips that desktop until it reloads.
- **Headers show `[REDACTED]` and desktop commands are refused.** The app is
  on Wi-Fi without a pairing code: pass the desktop's `pairingCode` to
  `init` (see [Trust and masked data](#trust-and-masked-data)).
- **Requests are missing.** Call `init` before the app's first request and
  leave `autoInterceptFetch` and `autoInterceptXHR` on. Report a transport
  that doesn't go through fetch or XHR [yourself](#other-transports);
  WebSockets need [`installWebSocketInterceptor()`](#websocket).
- **Logs are missing.** Leave `autoInterceptConsole` on and call `init`
  before you log. Some of React Native's own lines are left out on purpose
  (`Require cycle:`, `VirtualizedList:`, `LogBox`…), and so is a lone `{}`.
- **A crash doesn't show.** With `autoError` on, the SDK reports JavaScript
  errors, unhandled promise rejections and `console.error` calls from the
  moment `init` runs. A native crash usually ends the app before
  JavaScript can send it.
- **Nothing shows in a release build.** The SDK is off unless you pass
  `enabled: true`, and the capture also needs its `autoIntercept*` flags:
  see [Production safety](#production-safety).

## Links

- [Download the desktop app](https://github.com/ridelinktechs/devconnect-manage-kit#download)
- [Desktop guide](https://github.com/ridelinktechs/devconnect-manage-kit/blob/main/docs/guide.md)
- [Changelog](https://github.com/ridelinktechs/devconnect-manage-kit/blob/main/client_sdks/devconnect-react-native/CHANGELOG.md)
- [Source code](https://github.com/ridelinktechs/devconnect-manage-kit/tree/main/client_sdks/devconnect-react-native)
- [Report an issue](https://github.com/ridelinktechs/devconnect-manage-kit/issues)

## License

MIT. See [LICENSE](https://github.com/ridelinktechs/devconnect-manage-kit/blob/main/LICENSE).
