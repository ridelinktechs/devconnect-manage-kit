# Changelog

## 1.2.0 (2026-12-07)

- **Pairing over Wi-Fi**: new `pairingCode` option. The desktop must prove
  it knows the code before the app sends it anything; a Wi-Fi desktop
  without pairing gets every command refused (`not_paired`) and sees
  credential headers masked.
- **Protocol v2**: handshake with nonce, capabilities and trust;
  heartbeat (`server:ping` / `client:pong`); every desktop command is
  answered with its correlationId (result, `client:command_ack` or
  `client:command_rejected`).
- **Edit & resend**: `server:network:replay` resends the original request
  (last 100 kept) or the desktop's edit, tagged `replayOf`.
- **Breakpoints**: `server:breakpoints:update` / `server:breakpoint:resume`
  hold fetch and XHR requests or responses for the desktop to continue,
  edit or abort (`breakpointTimeoutMs`, default 60 s).
- **Mock rules** also answer XHR (axios included); throttle and offline
  apply to mocked responses.
- **Discovery**: a host you set is never replaced; auto mode checks a host
  answers as DevConnect, scans only the device's own subnet at most once a
  minute, reconnects with backoff, and hears the desktop's UDP beacon when
  `react-native-udp` is installed.
- **Bodies**: text cut at `maxBodyBytes` (256 KB) with `bodyTruncated`;
  images over 1 MB sent as their size; request events carry
  `bodyReplayable`. The offline queue is bounded to 1000 messages / 5 MB.
- **Fixes**: multipart uploads (RN's FormData has no `entries()`) no
  longer fail; frozen or shared fetch options work; the patched
  `XMLHttpRequest` keeps its statics and prototype; `disconnect()` stays
  disconnected; each install has its own device id; log metadata is an
  object or nothing; `console.log(error)` is no longer dropped; unhandled
  rejections are reported; release builds get no WebSocket or Apollo
  wrapper; password fields are masked in layout snapshots; encrypted
  storage reads are masked; no BigInt or TextEncoder needed; a query for a
  database the app didn't register fails instead of running on another.

## 1.1.0 (2026-11-20)

- **Database inspector**: new `DevConnect.registerDatabase(name, query)`
  (with the `DatabaseQuery` type) lets the desktop's Database page list
  tables and run SQL (`server:database:request_schema`,
  `server:database:query`).
- **Storage editing**: new `DevConnect.registerStorage(storageType, adapter)`
  (with the `StorageAdapter` type) lets the desktop's Storage page show,
  edit, delete and clear keys (`server:storage:write`,
  `server:storage:delete`, `server:storage:clear`).
- **Layout Inspector**: `server:layout:capture` returns the component tree
  plus a screenshot from the new `DevConnect.registerScreenshot(capture)`.
- **Desktop commands**: open a URL or deep link (`server:open_url`), show
  the dev menu (`server:dev_menu`), add latency or go offline
  (`server:network:throttle`), and replay a request
  (`server:network:replay`).
- **Mock server**: rules pushed from the desktop now take effect
  (`server:mock_rules_update` replaces the whole list; an empty list
  clears it).
- **State controls**: a Redux dispatch or `onStateRestore` handler that
  throws is reported to the desktop as an error log.
- **Large messages**: JSON over 1 MB is sent in acknowledged chunks
  (`client:chunk` / `server:chunk_ack`).
- **Handshake**: reports the SDK's real version (generated
  `src/version.ts`) instead of `1.0.0`.
- New `DevConnect.isListening()`: true while connected or while the first
  connection attempt is still under way, when changes are queued rather
  than lost.

## 1.0.9 (2026-08-25)

- **WebSocket inspector (Round 3)**: new `installWebSocketInterceptor()`
  patches `global.WebSocket` so every constructed socket automatically
  emits `client:ws_open`, `client:ws_frame`, and `client:ws_close`
  events to the DevConnect desktop. Idempotent — multiple calls are
  safe and return a cleanup function that restores the original
  constructor.
- **Apollo Link (Round 3)**: new `devConnectApolloLink` for Apollo
  Client. Captures GraphQL operation name, variables, response data,
  and errors, surfaces them in the GraphQL inspector on the desktop.
- **Source map uploader (Round 4)**: new `uploadSourceMap({ bundleName,
  buildId, mapPath | mapContent })` reads the Metro-generated
  `main.jsbundle.map` and ships it to the desktop so minified JS stack
  traces decode in the Error Inspector. SHA-256 map id, 5 MB cap,
  graceful fallback when `globalThis.crypto.subtle` is unavailable.
- **Mock server interceptor (Round 4)**: new `installMockServerInterceptor()`
  plus `setMockRules` / `findMockMatch` / `buildMockResponse` helpers.
  Desktop pushes rule sets down (`server:install_mock_rules`); the
  SDK patches `global.fetch` to match the regex + headers + scope
  and returns the canned response, with optional delay.

## 1.0.8 (2026-07-13)

- **Nested fetch dedup correctness**: the in-flight `fetch` tracker
  is now a `fetchStackCount` counter instead of an `isInsideFetch`
  boolean. When `fetch` calls itself recursively (e.g. a wrapper that
  internally calls `fetch` again), the counter stays positive for
  the entire outer call and only drops back to zero after both
  frames finish — preventing premature false negatives in XHR
  interception. Synchronous throws from `originalFetch()` are also
  handled separately so the counter always cleans up.

## 1.0.7 (2026-07-11)

- **Fetch / XHR dedup**: when the same request runs through both
  transports (e.g. `fetch` internally calls `XMLHttpRequest`, or a
  library wraps `fetch` with its own XHR wrapper), the SDK now
  tracks in-flight calls via a `fetchInFlight` counter and only
  emits a single `client:network:request_start` event. Previously
  duplicate rows showed up in DevConnect Manage Tool's network
  inspector. Hot-reload + host-cache features from 1.0.6 unchanged.

## 1.0.6 (2026-07-04)

- **Hot reload from desktop**: new public API
  `DevConnect.registerReloadHandler(() => { ... })`. The SDK now
  responds to `server:reload` and `server:hot_restart` messages from
  DevConnect Manage Tool — the default handler calls
  `DevSettings.reload()` (the same path the dev menu's "Reload"
  uses). Register a custom handler to wipe in-memory state before
  the reload.
- **AWS SDK v3 compatibility**: the fetch interceptor now handles
  the `fetch(request)` call shape used by `@aws-sdk/fetch-http-handler`,
  where the input is a fully-built `Request` object and `init` is
  `undefined`. All headers added by the signer middleware
  (`X-Amz-Date`, `Authorization`, …) are now captured correctly.
- **`Headers` instance tracking**: new `wrapFetchInit` and
  `readFinalHeaders` helpers track headers added to a real
  `Headers` instance after the interceptor reads them — fixes
  double-tracking and ensures the devtools-side request panel
  reflects the final headers actually sent.
- **Host cache identity verification**: the cached host entry now
  carries the desktop's stable `machineId`, and the SDK probes
  the server with a short-lived WebSocket on every reconnect to
  verify the cached IP still points at the same machine. Stale or
  mismatched entries are invalidated automatically — fixes the
  simulator/device-swap reconnect bug.
- **iOS device model fix**: prefer `interfaceIdiom` (iPhone / iPad /
  tvOS) over `systemName` so the device list shows the correct
  device shape regardless of iOS version.
- **Legacy cache invalidation**: caches written by older SDKs (no
  `machineId`) are now treated as absent instead of being trusted
  blindly.

## 1.0.5 (2026-06-12)

- `react-native` peer dependency constraint removed so the kit
  installs on any RN version.
- Auto-stringify object-shaped log payloads (prevent
  `[object Object]` in network inspector).
- Storage reporters for MMKV, EncryptedStorage, WatermelonDB,
  SQLite, Realm.

## 1.0.4 (2026-04-02)

- HTTP intercept for `fetch` and `axios` with full multipart /
  form-data body parsing.
- Redux / MobX / Zustand / Jotai / Valtio / XState reporters.
- AsyncStorage, MMKV, EncryptedStorage, WatermelonDB, SQLite,
  Realm reporters.

## 1.0.3 (2026-03-31)

- The `react-native` peer dependency constraint is removed, so the kit
  installs on any React Native version.

## 1.0.2 (2026-03-31)

- Log payloads that are objects are sent as JSON instead of
  `[object Object]`.

## 1.0.1 (2026-03-31)

- Storage reporters for MMKV, EncryptedStorage, WatermelonDB, SQLite and
  Realm, with wrappers that report the writes for you.
- State reporters for Jotai, Valtio, XState and Zustand, next to the
  existing Redux and MobX ones.
- The performance monitor, the memory-leak detector, the benchmark and
  the async tracker.
- A README for the SDK and more keywords on the package.

## 1.0.0 (2026-03-30)

- The first published release of `devconnect-manage-kit` for React
  Native: it captures `fetch` and axios with their bodies, the console,
  Redux and MobX state, and AsyncStorage, and it reports the device to
  the desktop app.
