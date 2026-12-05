# DevConnect Manage Kit — Flutter SDK

[![pub.dev](https://img.shields.io/pub/v/devconnect_manage_kit)](https://pub.dev/packages/devconnect_manage_kit)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](../../LICENSE)
[![Flutter](https://img.shields.io/badge/Flutter-%3E%3D3.0-02569B?logo=flutter)](https://flutter.dev)

Debug your Flutter app with [DevConnect Manage Tool](https://github.com/ridelinktechs/devconnect-manage-kit) — network, state, logs, storage, database, performance — all in one desktop tool.

## Install

```yaml
# pubspec.yaml
dependencies:
  devconnect_manage_kit: ^1.1.1
```

## Quick Start

```dart
import 'package:devconnect_manage_kit/devconnect_manage_kit.dart';

void main() async {
  await DevConnect.initAndRunApp(
    appName: 'MyApp',
    runApp: () async => runApp(const MyApp()),
  );
  // Done. Network + logs auto-captured.
}
```

Put the app's own setup (Firebase, prefs…) inside `runApp` too: it runs in
DevConnect's log zone. Calling `DevConnect.init` yourself instead? Keep it and
`runApp` in one zone:

```dart
void main() {
  DevConnect.runZoned(() async {
    await DevConnect.init(appName: 'MyApp');
    HttpOverrides.global = DevConnect.httpOverrides();
    runApp(const MyApp());
  });
}
```

## Config

```dart
await DevConnect.initAndRunApp(
  appName: 'MyApp',
  runApp: () async => runApp(const MyApp()),
  appVersion: '1.0.0',
  host: null,                  // null = auto-detect, '192.168.1.5' = manual
  port: 9090,                  // default: 9090
  pairingCode: 'K7QM-2PXA',    // the desktop's code, for Wi-Fi devices (see below)
  enabled: kDebugMode,         // false = off
  allowInRelease: false,       // true = also run in profile/release builds
  maxBodyBytes: 256 * 1024,    // text bodies past this are cut
  breakpointTimeoutMs: 60000,  // a request waits this long at a breakpoint
  autoInterceptHttp: true,     // true = auto-capture all HTTP requests
  autoInterceptLogs: true,     // true = auto-capture print/debugPrint
);
```

Disable auto-intercepts if you want manual control:

```dart
await DevConnect.initAndRunApp(
  appName: 'MyApp',
  runApp: () async => runApp(const MyApp()),
  autoInterceptHttp: false,    // disable auto — use Dio interceptor or manual report
  autoInterceptLogs: false,    // disable auto — use DevConnect.log/warn/error manually
);
```

## Connecting

With no `host`, the SDK finds the desktop by itself: the desktop it used
last, the emulator / USB hosts (`10.0.2.2`, `localhost` — `adb reverse`
counts), the desktop's UDP beacon, then the device's own Wi-Fi /24. A host
counts only when it answers as DevConnect, not merely on an open port. After
a drop it retries the last desktop with a backoff (1 s up to 30 s), scans
again at most once a minute and never while the app is in the background.
An explicit `host` is never replaced.

### Pairing over Wi-Fi

A phone on Wi-Fi reaches the desktop over your LAN, where any machine could
answer as "DevConnect". Copy the pairing code from the desktop (**Settings ›
Connection**) into the app:

```dart
await DevConnect.initAndRunApp(
  appName: 'MyApp',
  pairingCode: 'K7QM-2PXA',
  runApp: () async => runApp(const MyApp()),
);
```

The app then talks only to a desktop that proves it knows the code (an
HMAC of a fresh nonce): before that proof nothing but the handshake leaves
the app, and a desktop that fails it is dropped (`DevConnect: <host> failed
the pairing check` in the console) and skipped from then on. The code is
trimmed and upper-cased. It needs a DevConnect desktop with pairing (v2).

### Trust and credentials

A session is **trusted** over loopback (simulator, emulator, USB) or once
the desktop proved the pairing code. A Wi-Fi desktop without pairing is
**not**: it still sees the app's traffic, but credential headers
(`Authorization`, `Proxy-Authorization`, `Cookie`, `Set-Cookie`,
`X-Api-Key`, `X-Auth-Token`) arrive as `[REDACTED]`, and every command it
sends (storage edits, replays, breakpoints, mocks, deep links…) is refused.
Whatever the trust, password fields never leave the app (no text, no
screenshot of a screen showing one or of a `FLAG_SECURE` window) and secure
storage values are reported as `***`.

## Features

### Network

Auto-captured via `HttpOverrides`: anything on `dart:io`'s `HttpClient` —
http, Dio's default adapter, Chopper, Retrofit, GraphQL clients, OAuth2,
Image.network. Not captured: plugins that make their requests natively,
such as the Firebase SDKs (Firestore, Auth, Storage…) or `cronet_http`.

```dart
// Dio (optional, for Dio's own view). The interceptor mirrors Dio's API
// without depending on Dio, so hand its callbacks to InterceptorsWrapper:
final dc = DevConnect.dioInterceptor(
  responseFactory: Response.new,  // lets mock rules answer before any connection
  errorFactory: DioException.new, // lets a breakpoint's Abort fail the request
);
dio.interceptors.add(InterceptorsWrapper(
  onRequest: dc.onRequest,
  onResponse: dc.onResponse,
  onError: dc.onError,
));
```

A request the Dio (or GetConnect) interceptor reports is left out of the
`HttpOverrides` capture, so each shows once.

Bodies: text is cut at `maxBodyBytes` (256 KB) and flagged `bodyTruncated`;
images up to 1 MB are shown, bigger ones and other binary as `<N bytes>`.
A request whose shown body isn't its exact bytes is flagged
`bodyReplayable: false`.

#### Edit & resend

**Replay** on the desktop sends a request again exactly as the app sent it
(the SDK keeps the last 100 requests, headers unredacted, bodies up to 1 MB);
**Edit & resend** sends the method, URL, headers and text body you edited.
The new request is captured like any other, marked `replayOf` the original.
A request whose body the app no longer has and the desktop only shows cut is
refused (`body_unavailable`) rather than sent wrong.

#### Breakpoints

Breakpoints set on the desktop (method, URL regex, request and/or response
stage) hold matching requests — through `HttpOverrides` and the Dio
interceptor — until you **Continue** (with any edits to method, URL,
headers, text body, or the response's status, headers and body) or
**Abort** (the request fails with "Aborted by DevConnect breakpoint"). After
`breakpointTimeoutMs` (60 s) without an answer the request goes on
unchanged. Binary bodies are shown as `<N bytes>` and pass through as they
are. Breakpoints work in trusted sessions only.

#### gRPC

The SDK doesn't depend on `grpc`; paste this interceptor into your app:

```dart
import 'package:grpc/grpc.dart';

class DevConnectGrpcInterceptor extends ClientInterceptor {
  @override
  ResponseFuture<R> interceptUnary<Q, R>(ClientMethod<Q, R> method, Q request,
      CallOptions options, ClientUnaryInvoker<Q, R> invoker) {
    final end = DevConnect.reportGrpcCall(method.path, request: request);
    final response = invoker(method, request, options);
    response.then((r) => end(response: r), onError: (Object e) => end(error: e));
    return response;
  }

  @override
  ResponseStream<R> interceptStreaming<Q, R>(ClientMethod<Q, R> method,
      Stream<Q> requests, CallOptions options, ClientStreamingInvoker<Q, R> invoker) {
    final end = DevConnect.reportGrpcCall(method.path,
        requestStreaming: true, responseStreaming: true);
    final response = invoker(method, requests, options);
    response.trailers.then((_) => end(), onError: (Object e) => end(error: e));
    return response;
  }
}

// final stub = GreeterClient(channel, interceptors: [DevConnectGrpcInterceptor()]);
```

Each call shows in the desktop's **gRPC** tab with its status (`OK` or the
`GrpcError` code), latency and messages.

### Mock Server

Rules you save in the desktop's **Mock** tab reach the app when you click
**Push all**, with no app code, and answer matching requests with the rule's
status, body, headers and delay; each mocked request is listed in the
desktop's **Network › Mock Audit**. A rule matches on method, URL regex
(found anywhere in the URL), optional header regexes (names
case-insensitive; a request without the header never matches),
`scope.deviceIds` and `expiresAt`.

- Through `HttpOverrides` (on by default with `initAndRunApp`), every
  `dart:io` client is mocked: http, Dio's default adapter, Chopper… The
  connection is opened, then dropped before the request is sent, so the
  host must be reachable.
- Through the Dio interceptor with `responseFactory: Response.new` (above),
  requests are answered before any connection, whatever Dio's adapter. A
  mocked 4xx/5xx comes back as a plain `Response` there (Dio runs
  `validateStatus` only on real responses); via `HttpOverrides` it throws a
  `DioException` like a real error.
- WebSocket handshakes are never mocked.

### WebSocket

```dart
final socket = await DevConnect.websocketConnect('wss://api.example.com/ws');
// or wrap one you opened: DevConnectWebSocket.wrap(webSocket, url)
socket.listen((message) => print(message)); // received frames are captured
socket.add('{"type":"subscribe"}');         // so are sent frames
await socket.close(1000, 'done');           // one close event per connection
```

Read messages through the wrapper (`listen`, `await for`, `frames`):
listening to `socket.inner` directly skips the capture.

With `web_socket_channel` (or any channel with a `stream` and a `sink`),
use the wrapper's `stream` and `sink` in place of the channel's:

```dart
final channel = DevConnectWebSocketChannel(
    WebSocketChannel.connect(Uri.parse(url)), url);
channel.stream.listen(print);           // received frames are captured
channel.sink.add('{"type":"ping"}');    // so are sent ones
await channel.sink.close(1000, 'done'); // one close event per connection
```

### GraphQL

GraphQL requests already show up under Network. For the **GraphQL** tab
(operation, variables, data, errors), put this link in front of your
terminating link. It uses `gql_link`, which `graphql_flutter` and ferry
already depend on:

```dart
import 'dart:async';

import 'package:devconnect_manage_kit/devconnect_manage_kit.dart';
import 'package:gql/ast.dart';
import 'package:gql_exec/gql_exec.dart';
import 'package:gql_link/gql_link.dart';

/// Reports each operation to DevConnect's GraphQL tab.
class DevConnectGqlLink extends Link {
  @override
  Stream<Response> request(Request request, [NextLink? forward]) {
    final name = request.operation.operationName;
    final definition = request.operation.document.definitions
        .whereType<OperationDefinitionNode>()
        .where((d) => name == null || d.name?.value == name)
        .firstOrNull;
    final operation = name ?? definition?.name?.value; // null → "anonymous"
    final id = DevConnect.reportGraphQLOperation(
      operationName: operation,
      operationType: definition?.type.name ?? 'query',
      variables: request.variables,
    );
    final watch = Stopwatch()..start();
    void report({Response? response, Object? error}) =>
        DevConnect.reportGraphQLResponse(
          operationId: id,
          operation: operation,
          latencyMs: watch.elapsedMilliseconds,
          data: response?.data,
          errors: response?.errors,
          error: error?.toString(),
        );
    return forward!(request).transform(
      StreamTransformer<Response, Response>.fromHandlers(
        handleData: (response, sink) {
          report(response: response);
          sink.add(response);
        },
        handleError: (error, stackTrace, sink) {
          report(error: error);
          sink.addError(error, stackTrace);
        },
      ),
    );
  }
}

// final link = Link.from([DevConnectGqlLink(), HttpLink('https://api.example.com/graphql')]);
```

Not using `gql_link`? `DevConnect.reportGraphQLOperation(...)` returns an
`operationId`; pass it to `DevConnect.reportGraphQLResponse(...)` with the
`data` / `errors` (or the transport `error`) when the result arrives.

### Logs

Auto-captured via Zone: print, debugPrint, logger, talker, logging, fimber, simple_logger.

```dart
DevConnect.log('User logged in');
DevConnect.debug('Token refreshed', tag: 'Auth');
DevConnect.warn('Rate limit approaching');
DevConnect.error('Payment failed', stackTrace: StackTrace.current.toString());
```

### State

Supports: Riverpod, BLoC, Provider/ChangeNotifier, GetX and Signals out of
the box; anything else (MobX…) through `DevConnect.reportStateChange`.

```dart
// Riverpod (2 or 3): mix DevConnect into an observer of your own
final class DevConnectObserver extends ProviderObserver
    with DevConnectRiverpodObserver {}

ProviderScope(observers: [DevConnectObserver()], child: const MyApp());
// providers added, updated and disposed; failures as error logs

// GetX
final count = 0.obs;
DevConnectGetX.observe('count', count); // each new value
GetMaterialApp(logWriterCallback: DevConnectGetX.logWriter, home: const Home());

// BLoC: from your own BlocObserver
class AppBlocObserver extends BlocObserver {
  @override
  void onChange(BlocBase bloc, Change change) {
    super.onChange(bloc, change);
    DevConnect.reportBlocChange(
      blocName: bloc.runtimeType.toString(),
      fromState: change.currentState.toString(),
      toState: change.nextState.toString(),
    );
  }
}

// Anything else
DevConnect.reportStateChange(
  stateManager: 'mobx',
  action: 'cart changed',
  nextState: {'items': cart.items.length},
);
```

#### Controls from the desktop

State Inspector › **Controls** watches state paths with no app code. Restoring
a snapshot and dispatching an action call these handlers; set them after
`DevConnect.init`:

```dart
// Restore: apply a snapshot sent from the desktop
DevConnect.onStateRestore = (state) => store.restore(state);

// Dispatch action: the desktop sends a map such as {'type': 'LOGOUT'}
DevConnect.onReduxDispatch = (action) => store.dispatch(action);
```

A throw in either handler shows in the desktop's Console.

### Storage

Supports: SharedPreferences, Hive, Realm, SecureStorage, MMKV, ObjectBox, Sembast, sqflite, Floor.

Each library has 2 options: **auto** (wrap once, everything reported) or **manual** (you control what gets reported). Choose per library.

#### SharedPreferences

```dart
// Option 1: Auto — wrap once, all get/set/remove auto-reported
final prefs = DevConnectSharedPreferences.wrap(await SharedPreferences.getInstance());
prefs.setString('token', 'abc');  // auto-reported
prefs.getString('token');          // auto-reported
prefs.remove('token');             // auto-reported

// Option 2: Manual — report only what you want
final sp = DevConnect.sharedPreferencesReporter();
await prefs.setString('token', 'abc');
sp.reportWrite('token', 'abc');   // only this gets reported
```

#### Hive

```dart
// Option 1: Auto
final box = DevConnectHiveBox.wrap(await Hive.openBox('settings'));
box.put('darkMode', true);  // auto-reported
box.get('darkMode');         // auto-reported

// Option 2: Manual
final hive = DevConnect.hiveReporter();
await box.put('darkMode', true);
hive.reportWrite('darkMode', true);
```

#### SecureStorage

```dart
// Option 1: Auto (values reported as ***)
final secure = DevConnectSecureStorage.wrap(FlutterSecureStorage());
await secure.write(key: 'token', value: 'secret');  // auto-reported as ***

// Option 2: Manual — report only the operations you choose (also as ***)
final reporter = DevConnect.secureStorageReporter();
await storage.write(key: 'token', value: 'secret');
reporter.reportWrite('token', value: 'secret');
```

#### MMKV

```dart
// Option 1: Auto
final mmkv = DevConnectMMKVWrapper.wrap(MMKV.defaultMMKV());
mmkv.encodeString('token', 'abc');  // auto-reported

// Option 2: Manual
final reporter = DevConnect.mmkvReporter();
mmkv.encodeString('token', 'abc');
reporter.reportWrite('token', value: 'abc');
```

#### Sembast

```dart
// Option 1: Auto
final store = DevConnectSembastStore.wrap(intMapStoreFactory.store('settings'), db);
await store.record(1).put({'theme': 'dark'});  // auto-reported

// Option 2: Manual
final reporter = DevConnect.sembastReporter();
await storeRef.record(1).put(db, {'theme': 'dark'});
reporter.reportWrite('settings:1', {'theme': 'dark'});
```

#### Realm, ObjectBox, Floor, sqflite (manual only)

```dart
// Realm
final realm = DevConnect.realmReporter();
realm.reportWrite('User', {'name': 'John', 'age': 25});
realm.reportRead('User', queryResults);
realm.reportDelete('User');

// ObjectBox
final obx = DevConnect.objectBoxReporter();
obx.reportWrite('User', {'name': 'John'});
obx.reportRead('User', queryResults);

// Floor (ORM on SQLite)
final floor = DevConnect.floorReporter();
floor.reportWrite('users', {'id': 1, 'name': 'John'});
floor.reportRead('SELECT * FROM users', results);

// sqflite
final sqf = DevConnect.sqfliteReporter();
sqf.reportWrite('INSERT INTO users', {'name': 'John'});
sqf.reportRead('SELECT * FROM users', results);
```

#### Generic (any key-value store)

```dart
final custom = DevConnectStorage(storageType: 'my_custom_store');
custom.reportWrite('key', 'value');
custom.reportRead('key', 'value');
custom.reportDelete('key');
```

### Database

Supports: Drift, Isar, sqflite.

```dart
// Drift: every statement, through a drift QueryInterceptor
import 'package:drift/drift.dart';

class DevConnectDriftInterceptor extends QueryInterceptor {
  final _reporter = DevConnect.driftReporter();

  Future<T> _run<T>(String sql, List<Object?> args, Future<T> Function() run) async {
    final watch = Stopwatch()..start();
    try {
      final result = await run();
      _reporter.reportQuery(sql: sql, args: args, duration: watch.elapsed,
          rowCount: result is List ? result.length : null);
      return result;
    } catch (e) {
      _reporter.reportQuery(sql: sql, args: args, duration: watch.elapsed, error: '$e');
      rethrow;
    }
  }

  @override
  Future<List<Map<String, Object?>>> runSelect(
          QueryExecutor executor, String statement, List<Object?> args) =>
      _run(statement, args, () => executor.runSelect(statement, args));
  @override
  Future<int> runInsert(QueryExecutor executor, String statement, List<Object?> args) =>
      _run(statement, args, () => executor.runInsert(statement, args));
  @override
  Future<int> runUpdate(QueryExecutor executor, String statement, List<Object?> args) =>
      _run(statement, args, () => executor.runUpdate(statement, args));
  @override
  Future<int> runDelete(QueryExecutor executor, String statement, List<Object?> args) =>
      _run(statement, args, () => executor.runDelete(statement, args));
}

// AppDatabase(QueryExecutor e) : super(e.interceptWith(DevConnectDriftInterceptor()));

// Isar
final isarReporter = DevConnect.isarReporter();
final users = await isar.users.where().findAll();
isarReporter.reportQuery('User', filter: 'where().findAll()', resultCount: users.length);
```

### Performance

With `autoPerformance` (on by default) the desktop's **Perf** tab fills in on
its own: FPS (over the time frames were drawn, so an idle screen doesn't
read as a slow one), frame build and raster times, jank frames, CPU, memory,
threads (Android) and startup time. Report your own metrics too; a type the
desktop doesn't know shows as custom, named by its `label`:

```dart
DevConnect.reportPerformanceMetric(metricType: 'fps', value: 58.5, label: 'Main Thread FPS');
DevConnect.reportPerformanceMetric(metricType: 'image_decode_ms', value: 12, label: 'Image decode');
```

### Benchmark

With `autoBenchmark` (on by default) the desktop's **Bench** tab times the
app's startup (Dart VM initialized, first frame, fully interactive) and each
stay in the background. Time your own flows step by step:

```dart
DevConnect.benchmarkStart('loadHome');
await fetchUser();
DevConnect.benchmarkStep('loadHome');
await fetchPosts();
DevConnect.benchmarkStop('loadHome');
```

### Errors

Uncaught errors are captured on their own (`autoError`, on by default):
framework errors (`FlutterError.onError`) and uncaught async errors
(`PlatformDispatcher.onError`), each with its stack trace in the desktop's
**Errors** tab. Your own handlers (Crashlytics, Sentry…) keep working: errors
are handed on to them, and handlers set later in `main` are wrapped once the
first frame is out, so DevConnect still sees what they catch.

#### Native crashes

The SDK is a small Flutter plugin that also reports crashes the OS
recorded, as `client:crash` events in the Errors tab:

- **Android 11+**: on start, the app's exits since the last launch by a
  Java/Kotlin crash, a native crash or an ANR (`ApplicationExitInfo`), with
  the ANR's thread dump or the readable part of a native tombstone (Android
  12+) as the stack trace.
- **iOS 14+**: the crash diagnostics MetricKit delivers (usually on the next
  launch; none while the Xcode debugger is attached), with their call stack
  tree.

Nothing runs natively until DevConnect starts, so release builds stay
untouched. macOS, Windows and Linux have no native side.

### Memory Leaks

The leak detector (`autoMemoryLeak`, on by default) watches the process's
memory (RSS): after a 30 s settle, memory that rises on every one of 10
samples (100 s) by more than 20 MB is reported once to the desktop's
**Leaks** tab, and again only after another 20 MB. Report your own:

```dart
DevConnect.reportMemoryLeak(
  leakType: 'growing_collection',
  objectName: 'imageCache',
  detail: 'Map grows without bound: 15,200 entries, expected under 500',
  severity: 'critical', // info, warning (default) or critical
  retainedSizeBytes: 48000000,
);
```

### Display

Send any value to watch in the desktop's **Display** tab; each call adds a
snapshot:

```dart
DevConnect.display(
  'Feature Flags',
  value: {'newCheckout': true, 'wishlist': false},
  preview: 'newCheckout on · wishlist off',
);
```

### Async Operations

Report the start and the end of async work; the desktop's **Async** tab
shows each with its duration:

```dart
DevConnect.reportAsyncOperation(
  operationType: 'async_task', // or background_job, saga_call, custom, ...
  description: 'fetchProducts',
  status: 'start',
);
final products = await api.fetchProducts();
DevConnect.reportAsyncOperation(
  operationType: 'async_task',
  description: 'fetchProducts',
  status: 'resolve', // or 'reject', with error: '...'
  duration: 312,
  result: {'items': products.length},
);
```

### Custom Commands

```dart
DevConnect.registerCommand('clearCache', (args) {
  return {'cleared': true};
});
```

Registered commands show up in the desktop's **Commands** tab, where you
run them with optional JSON args and see what they return (async handlers
are awaited; a throw shows as the error).

### Database Browser

Let the desktop's **Database** tab browse your SQLite tables and run SQL:

```dart
DevConnect.registerDatabase('app.db', db.rawQuery); // sqflite
```

Any `Future<List<Map<String, Object?>>> Function(String sql)` works (drift:
`(sql) async => [for (final r in await db.customSelect(sql).get()) r.data]`).
Results are capped at 1000 rows.

### Storage Editing

The desktop's **Storage** tab lists, edits, deletes and clears
SharedPreferences (through the wrapper above). An edit keeps the type the
key holds — `2` typed into a double stays a double, so `getDouble` still
works; a value that doesn't fit the type is refused. For any other store:

```dart
DevConnect.registerStorage('hive:settings', DevConnectStorageAdapter(
  getAll: () => box.toMap().map((k, v) => MapEntry('$k', v)),
  set: box.put,
  remove: box.delete,
  clear: box.clear,
));
```

### Layout Inspector

Nothing to set up: the desktop's **Layout** tab captures a screenshot and
the widget tree, with each widget's bounds, properties and padding. What
text fields hold is never sent (an obscured field's controller shows as
`••••`), and there is no screenshot while a password field is on screen or
the window has `FLAG_SECURE`. Click **Capture** whenever you want the
current screen;
[the desktop guide](https://github.com/ridelinktechs/devconnect-manage-kit#layout-inspector)
covers picking elements, zooming and measuring.

### Hot Reload / Hot Restart from Desktop

Since **1.0.5** — let DevConnect Manage Tool trigger a hot-reload
(`server:reload`) or a hot-restart (`server:hot_restart`) on your
app from the desktop. Both default to `WidgetsBinding.reassembleApplication`,
the same path `flutter run -r` uses for hot-reload outside the IDE.

```dart
// Optional: wipe in-memory caches before the reload
DevConnect.onReloadRequest = () {
  myCache.clear();
  WidgetsBinding.instance.reassembleApplication();
};

// Optional: true hot-restart semantics (the Flutter IDE's heavier
// variant — every State torn down): remount the root under a new key
final appKey = ValueNotifier<Key>(UniqueKey());
runApp(ValueListenableBuilder<Key>(
  valueListenable: appKey,
  builder: (_, key, __) => MyApp(key: key),
));
DevConnect.onHotRestartRequest = () => appKey.value = UniqueKey();
```

> Works in debug builds only — production no-ops.

### Commands and answers

Every command the desktop sends gets an answer: its result (layout,
database, storage, custom command), `client:command_ack`, or
`client:command_rejected` with the reason (`not_paired`, `unsupported`,
`no_handler`, `body_unavailable`, `error: …`), so the desktop can tell a
command that failed from one that went through. Messages over 256 KB go out
in pieces the desktop acknowledges one by one.

## Production Safety

Off in profile and release builds whatever `enabled` says: no discovery, no
socket, no capture, and `httpOverrides()`, `dioInterceptor()` and
`runZoned()` only pass traffic through. To use DevConnect in such a build
anyway (an internal QA build, say), opt in explicitly:

```dart
await DevConnect.initAndRunApp(
  appName: 'MyApp',
  allowInRelease: true,       // runs outside debug builds too
  pairingCode: 'K7QM-2PXA',   // strongly advised then
  runApp: () async => runApp(const MyApp()),
);

// Explicitly disable
DevConnect.init(appName: 'MyApp', enabled: false);
```

## Links

- [Main Repository](https://github.com/ridelinktechs/devconnect-manage-kit)
- [Desktop App Download](https://github.com/ridelinktechs/devconnect-manage-kit/releases)
- [Full Documentation](https://github.com/ridelinktechs/devconnect-manage-kit#sdks)
- [Using the desktop app, page by page](https://github.com/ridelinktechs/devconnect-manage-kit#using-the-desktop-app)

## License

MIT - by [ridelinktechs](https://github.com/ridelinktechs)
