# DevConnect Manage Kit — Flutter SDK

[![pub.dev](https://img.shields.io/pub/v/devconnect_manage_kit)](https://pub.dev/packages/devconnect_manage_kit)
[![Flutter](https://img.shields.io/badge/Flutter-3.19%2B-02569B?logo=flutter)](https://flutter.dev)
[![License: MIT](https://img.shields.io/badge/license-MIT-green)](https://github.com/ridelinktechs/devconnect-manage-kit/blob/main/LICENSE)
[![Desktop app](https://img.shields.io/badge/desktop%20app-macOS%20%7C%20Windows-1b57b0)](https://github.com/ridelinktechs/devconnect-manage-kit#download)

Debug your Flutter app with [DevConnect Manage Kit](https://github.com/ridelinktechs/devconnect-manage-kit): logs, network, state, storage, databases, crashes, performance and the layout inspector, live in one desktop app. One `initAndRunApp` call captures every request made through `dart:io` and the app's `print` and `debugPrint` output.

![Network: a request's response as a tree](https://raw.githubusercontent.com/ridelinktechs/devconnect-manage-kit/main/docs/screenshots/network-detail.png)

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
| Flutter | 3.19 |
| Dart | 3.3 (needed by `device_info_plus` 11) |
| Platforms | Android, iOS, macOS, Windows, Linux (not web) |

> [!IMPORTANT]
> **iPhone and iPad:** add `NSLocalNetworkUsageDescription` to
> `ios/Runner/Info.plist`. iOS asks the user before the app reaches the
> desktop on Wi-Fi and shows this text. Apple's optional
> `com.apple.developer.networking.multicast` entitlement lets the SDK
> receive the desktop's UDP beacon; without it the SDK scans the Wi-Fi
> network instead. The Simulator needs neither.

> [!IMPORTANT]
> **macOS apps:** add `com.apple.security.network.client` to
> `macos/Runner/DebugProfile.entitlements`, or the sandbox blocks the
> connection.

## Install

```yaml
# pubspec.yaml
dependencies:
  devconnect_manage_kit: ^1.1.1
```

Or from the command line:

```sh
flutter pub add devconnect_manage_kit
```

The package brings in `uuid`, `device_info_plus` and `crypto`, and is a
Flutter plugin with a small native part on Android and iOS
([native crashes](#native-crashes)). It depends on none of the libraries it
works with (Dio, Riverpod, BLoC, Hive…): their hooks below take a few lines
in your app.

## Quick start

Initialize DevConnect in `main`, around your app's start. In a profile or
release build it does nothing ([Production safety](#production-safety)).

### initAndRunApp

The recommended setup:

```dart
import 'package:devconnect_manage_kit/devconnect_manage_kit.dart';

void main() async {
  await DevConnect.initAndRunApp(
    appName: 'MyApp',
    runApp: () async => runApp(const MyApp()),
  );
  // Done: network and logs are captured.
}
```

Run the app on an emulator or simulator with the desktop app open: its
requests, logs, errors and performance show up. Put the app's own setup
(Firebase, prefs…) inside `runApp` too: it runs in DevConnect's log zone.

### Your own zone

Calling `DevConnect.init` yourself instead? Keep it and `runApp` in one
zone, and install the HTTP capture yourself:

```dart
import 'dart:io';

import 'package:devconnect_manage_kit/devconnect_manage_kit.dart';

void main() {
  DevConnect.runZoned(() async {
    await DevConnect.init(appName: 'MyApp');
    HttpOverrides.global = DevConnect.httpOverrides();
    runApp(const MyApp());
  });
}
```

`DevConnect.runZoned` captures `print` and `debugPrint` the way
`initAndRunApp` does, and `DevConnect.httpOverrides()` captures HTTP.

## Configuration

```dart
await DevConnect.initAndRunApp(
  appName: 'MyApp',                          // required: the app's name in the desktop
  runApp: () async => runApp(const MyApp()), // required: starts your app
  appVersion: '1.0.0',                       // default '1.0.0'
  versionCode: '42',                         // default null: build number, sent with appVersion
  host: null,                                // default null: auto-detect; '192.168.1.5' = that desktop, never replaced
  port: 9090,                                // default 9090: the desktop's port
  auto_: true,                               // default true: discover the desktop when host is null; false = 10.0.2.2 on Android, else localhost
  pairingCode: 'K7QM-2PXA',                  // default null: the desktop's code, for devices on Wi-Fi (see Pairing over Wi-Fi)
  enabled: kDebugMode,                       // default true: false = off (profile and release builds stay off unless allowInRelease)
  allowInRelease: false,                     // default false: true = also run in profile and release builds
  maxBodyBytes: 256 * 1024,                  // default 256 KB: text bodies past this are cut
  breakpointTimeoutMs: 60000,                // default 60 s: how long a request waits at a breakpoint
  autoInterceptHttp: true,                   // default true: capture all HTTP through dart:io (HttpOverrides)
  autoInterceptLogs: true,                   // default true: capture print and debugPrint
  autoPerformance: true,                     // default true: see Performance
  autoMemoryLeak: true,                      // default true: see Memory leaks
  autoBenchmark: true,                       // default true: see Benchmark
  autoError: true,                           // default true: see Errors and crashes
);
```

`DevConnect.init` takes the same options, without `runApp`,
`autoInterceptHttp` and `autoInterceptLogs` ([Your own zone](#your-own-zone)).

Turn off the automatic capture you'd rather do by hand:

```dart
await DevConnect.initAndRunApp(
  appName: 'MyApp',
  runApp: () async => runApp(const MyApp()),
  autoInterceptHttp: false,    // report requests with the Dio interceptor or by hand instead
  autoInterceptLogs: false,    // log with DevConnect.log / warn / error instead
);
```

```dart
DevConnect.isConnected;         // true once the handshake with the desktop is done
await DevConnect.disconnect();  // closes the connection to the desktop; it stays closed
```

## Connecting

With no `host`, the SDK first tries the desktop it used last, then finds
one by itself:

- **Emulator, simulator, USB.** It tries `10.0.2.2` (Android emulator) and
  `localhost` (iOS Simulator, desktop apps, and an Android device on USB
  after `adb reverse`).
- **Wi-Fi.** It listens for the desktop's UDP beacon, then scans the
  device's own Wi-Fi /24.
- **An explicit `host`** is used as given and never replaced.

A host counts only when it answers as DevConnect, not merely on an open
port. After a drop the SDK retries the last desktop with a backoff (1 s up
to 30 s), scans again at most once a minute and never while the app is in
the background.

### Pairing over Wi-Fi

A phone on Wi-Fi reaches the desktop over your LAN, where any machine could
answer as "DevConnect". Copy the pairing code from the desktop
(**Settings → Connection**) into the app:

```dart
await DevConnect.initAndRunApp(
  appName: 'MyApp',
  pairingCode: 'K7QM-2PXA',
  runApp: () async => runApp(const MyApp()),
);
```

The app then talks only to a desktop that proves it knows the code (an
HMAC of a fresh nonce): before that proof nothing but the handshake leaves
the app, and a desktop that fails it is dropped
(`DevConnect: <host> failed the pairing check` in the console) and skipped
until the app restarts. The code is trimmed and upper-cased. It needs a
DevConnect desktop with pairing (v2).

> [!IMPORTANT]
> A device on Wi-Fi without the pairing code still sends its logs and
> traffic, but with credentials masked, and every desktop command is refused
> ([Trust and masked data](#trust-and-masked-data)).

### Trust and masked data

| Connection | Trust | Desktop commands | Credential headers |
| --- | --- | --- | --- |
| Simulator, emulator, USB (loopback) | Trusted | Allowed | Shown |
| Wi-Fi with the desktop's `pairingCode` | Trusted | Allowed | Shown |
| Wi-Fi without `pairingCode` | Not trusted | Refused (`not_paired`) | `[REDACTED]` |

An untrusted desktop still sees the app's traffic, but the `Authorization`,
`Proxy-Authorization`, `Cookie`, `Set-Cookie`, `X-Api-Key` and
`X-Auth-Token` headers arrive as `[REDACTED]`, and every command it sends
(storage edits, replays, breakpoints, mocks, deep links…) is refused.
Whatever the trust, password fields never leave the app (no text, no
screenshot of a screen showing one or of a `FLAG_SECURE` window), and secure
storage values are reported as `***` unless the app passes
`maskValues: false` ([SecureStorage](#securestorage)).

## Features

### Network

Every request made through `dart:io`'s `HttpClient` is captured through
`HttpOverrides`, which `initAndRunApp` installs: http, Dio's default
adapter, Chopper, Retrofit, GraphQL clients, OAuth2, `Image.network`. Each
shows on the desktop's **Network** page.

Bodies: text is cut at `maxBodyBytes` (256 KB) and flagged `bodyTruncated`;
images up to 1 MB are shown, bigger ones and other binary as `<N bytes>`.
A request whose shown body isn't its exact bytes is flagged
`bodyReplayable: false`.

> [!NOTE]
> Not captured: plugins that make their requests natively, such as the
> Firebase SDKs (Firestore, Auth, Storage…) or `cronet_http`. Report those
> [by hand](#other-clients).

> [!IMPORTANT]
> **Your own `HttpOverrides.global`:** set it before `initAndRunApp` (or
> `init`). DevConnect wraps the one already set, while one set later
> replaces DevConnect's and its requests are no longer captured.

#### Dio

Optional, for Dio's own view of each request. The interceptor mirrors
Dio's API without depending on Dio, so hand its callbacks to
`InterceptorsWrapper`:

```dart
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

#### GetConnect

Optional, for GetConnect's own view, for example in your GetConnect's
`onInit`:

```dart
final onRequest = DevConnect.getConnectModifier();
final onResponse = DevConnect.getConnectResponseModifier();
httpClient.addRequestModifier<dynamic>((request) => onRequest(request));
httpClient.addResponseModifier<dynamic>((request, response) => onResponse(request, response));
```

A request the Dio or GetConnect interceptor reports is left out of the
`HttpOverrides` capture, so each shows once.

#### Other clients

Report a request made outside `dart:io` (a native plugin, `cronet_http`),
or any request while `autoInterceptHttp` is off, by hand. The second call,
with the same `requestId`, completes it:

```dart
final id = 'req-${DateTime.now().microsecondsSinceEpoch}';
final start = DateTime.now().millisecondsSinceEpoch;
DevConnect.reportNetworkStart(requestId: id, method: 'GET', url: url);
// … the request runs
DevConnect.reportNetworkComplete(
  requestId: id,
  method: 'GET',
  url: url,
  statusCode: 200,
  startTime: start,
  responseHeaders: {'content-type': 'application/json'},
  responseBody: body,
);
```

#### Replay, edit and resend

**Replay** on the desktop sends a request again exactly as the app sent it
(the SDK keeps the last 100 requests, headers unredacted, bodies up to
1 MB); **Edit & resend** sends the method, URL, headers and text body you
edited. The new request is captured like any other, marked `replayOf` the
original. A request whose body the app no longer has and the desktop only
shows cut is refused (`body_unavailable`) rather than sent wrong.

#### Breakpoints

Breakpoints set in **Network → Breakpoints** (method, URL regex, request
and/or response stage) hold matching requests — through `HttpOverrides`
and the Dio interceptor — until you **Continue** (with any edits to method,
URL, headers, text body, or the response's status, headers and body) or
**Abort** (the request fails with "Aborted by DevConnect breakpoint"). With
the Dio interceptor, Abort needs `errorFactory: DioException.new`; without
it, Abort lets the request go on. After `breakpointTimeoutMs` (60 s)
without an answer the request goes on unchanged. Binary bodies are shown as
`<N bytes>` and pass through as they are. Breakpoints work in trusted
sessions only.

### Mock server

Rules you save in the desktop's **Mock** page reach the app when you click
**Push all**, with no app code, and answer matching requests with the
rule's status, body, headers and delay; each mocked request is listed in
**Network → Mock Audit**. A rule matches on method, URL regex (found
anywhere in the URL), optional header regexes (names case-insensitive; a
request without the header never matches), `scope.deviceIds` and
`expiresAt`.

- Through `HttpOverrides` (on by default with `initAndRunApp`), every
  `dart:io` client is mocked: http, Dio's default adapter, Chopper… The
  connection is opened, then dropped before the request is sent, so the
  host must be reachable.
- Through the [Dio interceptor](#dio) with `responseFactory: Response.new`,
  requests are answered before any connection, whatever Dio's adapter. A
  mocked 4xx/5xx comes back as a plain `Response` there (Dio runs
  `validateStatus` only on real responses); via `HttpOverrides` it throws a
  `DioException` like a real error.
- WebSocket handshakes are never mocked.

### WebSocket

Open the socket through DevConnect, or wrap it, and its traffic shows in
**Network → Protocols**:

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

A socket the SDK doesn't wrap can report its frames by hand. `direction` is
`send` or `receive`; `opcode` is `text`, `binary`, `ping`, `pong` or `close`:

```dart
DevConnect.reportWebSocketFrame(url: url, direction: 'receive', opcode: 'text', payload: message);
```

### GraphQL

GraphQL requests already show on the **Network** page. For
**Network → Protocols** (operation, variables, data, errors), put this link
in front of your terminating link. It uses `gql_link`, which
`graphql_flutter` and ferry already depend on:

```dart
import 'dart:async';

import 'package:devconnect_manage_kit/devconnect_manage_kit.dart';
import 'package:gql/ast.dart';
import 'package:gql_exec/gql_exec.dart';
import 'package:gql_link/gql_link.dart';

/// Reports each operation to DevConnect's Network → Protocols.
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
`data` / `errors` (or the transport `error`) when the result arrives, or the
operation stays pending on the desktop.

### gRPC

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
    // The trailers complete even when the call fails, so read its status there.
    response.trailers.then((trailers) {
      final code = int.tryParse(trailers['grpc-status'] ?? '') ?? StatusCode.unknown;
      end(error: code == StatusCode.ok ? null : GrpcError.custom(code, trailers['grpc-message']));
    }, onError: (Object e) => end(error: e));
    return response;
  }
}

// final stub = GreeterClient(channel, interceptors: [DevConnectGrpcInterceptor()]);
```

Each call shows in **Network → Protocols** with its status (`OK` or the
`GrpcError` code), latency and messages.

### Logs

`print` and `debugPrint` are captured inside the zone `initAndRunApp` (or
`DevConnect.runZoned`) runs your app in, and so are the logging libraries
that print: logger, talker, logging, fimber, simple_logger. Each line shows
on the desktop's **Console** page. Log directly too; each call also takes a
`tag` and a `metadata` map:

```dart
DevConnect.log('User logged in');
DevConnect.debug('Token refreshed', tag: 'Auth');
DevConnect.warn('Rate limit approaching');
DevConnect.error('Payment failed', stackTrace: StackTrace.current.toString());
```

#### Tagged logger

A logger with its own tag, with `debug`, `info`, `warn` and `error`:

```dart
final log = DevConnect.logger('Auth');
log.info('Signed in', metadata: {'userId': 42});
log.error('Refresh failed', stackTrace: StackTrace.current.toString());
```

#### loggy

loggy's `logPrinter` takes a `LoggyPrinter`, a type this package doesn't
depend on, so forward the records from a printer of your own. Each keeps
its level, its logger's name as the tag, and its error and stack trace:

```dart
import 'package:devconnect_manage_kit/devconnect_manage_kit.dart';
import 'package:loggy/loggy.dart';

class DevConnectLoggy extends LoggyPrinter {
  const DevConnectLoggy();

  // innerPrinter (optional) still prints each record as before
  static final _printer = DevConnect.loggyPrinter(innerPrinter: const PrettyPrinter());

  @override
  void onLog(LogRecord record) => _printer.onLog(record);
}

// Loggy.initLoggy(logPrinter: const DevConnectLoggy());
```

#### Navigation

Each push, pop, replace and remove is logged with the tag `Navigation`,
with the route's name, the route it came from and its arguments:

```dart
MaterialApp(navigatorObservers: [DevConnect.navigationObserver()]);
GoRouter(observers: [DevConnect.navigationObserver()], routes: routes);
```

### State

Riverpod, BLoC, GetX, Provider and Signals have their own hooks below;
anything else (MobX…) reports through `DevConnect.reportStateChange`.
Changes show on the desktop's **State** page.

#### Riverpod

```dart
// Riverpod 2 or 3: mix DevConnect into an observer of your own
final class DevConnectObserver extends ProviderObserver
    with DevConnectRiverpodObserver {}

ProviderScope(observers: [DevConnectObserver()], child: const MyApp());
```

Providers added, updated and disposed show as state changes; a provider
that fails shows as an error log.

#### BLoC

From your own `BlocObserver`:

```dart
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

Bloc.observer = AppBlocObserver();
```

#### GetX

```dart
final count = 0.obs;
DevConnectGetX.observe('count', count); // each new value; cancel the returned subscription to stop
GetMaterialApp(logWriterCallback: DevConnectGetX.logWriter, home: const Home());
```

`logWriter` sends GetX's own logs (controllers created and deleted, route
changes) to the **Console**.

#### Provider

```dart
// Provider / ChangeNotifier: walks the widget tree for provider values when
// the app resumes, on refresh(), and every pollEvery if you set it. Call it
// after initAndRunApp (or init): it needs the Flutter binding.
DevConnect.providerWalker().install(pollEvery: const Duration(seconds: 2));
DevConnect.providerWalker().refresh();

// Or report a value yourself
DevConnect.reportProviderUpdate(providerName: 'CartModel', previousValue: 1, newValue: 2);
```

#### Signals

```dart
// Report each new value from an effect
final counter = signal(0);
final signals = DevConnect.signalsObserver();
effect(() => signals.reportChange('counter', newValue: counter.value));
```

#### Other state managers

```dart
DevConnect.reportStateChange(
  stateManager: 'mobx',
  action: 'cart changed',
  nextState: {'items': cart.items.length},
);

// The whole state at once
DevConnect.sendStateSnapshot(stateManager: 'cart', state: {'items': 2});
```

#### Controls from the desktop

**State → Controls** watches state paths with no app code. Restoring a
snapshot and dispatching an action call these handlers; set them after
`DevConnect.init`:

```dart
// Restore: apply a snapshot sent from the desktop
DevConnect.onStateRestore = (state) => store.restore(state);

// Dispatch action: the desktop sends a map such as {'type': 'LOGOUT'}
DevConnect.onReduxDispatch = (action) => store.dispatch(action);
```

A throw in either handler shows in the desktop's **Console**.

### Storage

SharedPreferences, Hive, SecureStorage, MMKV and Sembast have two options,
chosen per store: **auto** (wrap the store once and every operation is
reported) or **manual** (report only what you choose). Realm has a reporter
and a wrapper; ObjectBox, Floor and sqflite are reported by hand.
Operations show on the desktop's **Storage** page.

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

The wrapper also makes the store editable from the desktop
([Edit from the desktop](#edit-from-the-desktop)).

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

Values show as `***` unless you pass `maskValues: false` to `wrap` or
`secureStorageReporter`.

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

#### Realm

```dart
final reporter = DevConnect.realmReporter();
reporter.reportWrite('User', {'name': 'John', 'age': 25});
reporter.reportRead('User', queryResults);
reporter.reportDelete('User');
```

Or wrap Realm calls; each wrapper runs the block, reports it and returns its
result (`writeAsync`, `queryAsync` and `deleteAsync` take async blocks):

```dart
final rw = DevConnect.realmWrapper();
rw.write('User', () => realm.write(() => realm.add(User('John'))));
final users = rw.query('User', () => realm.all<User>().toList());
rw.delete('User', () => realm.write(() => realm.delete(user)));
```

#### ObjectBox

```dart
final obx = DevConnect.objectBoxReporter();
obx.reportWrite('User', {'name': 'John'});
obx.reportRead('User', queryResults);
```

#### Floor

```dart
// Floor (ORM on SQLite)
final floor = DevConnect.floorReporter();
floor.reportWrite('users', {'id': 1, 'name': 'John'});
floor.reportRead('SELECT * FROM users', results);
```

#### sqflite

```dart
final sqf = DevConnect.sqfliteReporter();
sqf.reportWrite('INSERT INTO users', {'name': 'John'});
sqf.reportRead('SELECT * FROM users', results);
```

To browse the database's tables and run SQL from the desktop, see
[Browse from the desktop](#browse-from-the-desktop).

#### Other stores

Any other key-value store:

```dart
final custom = DevConnectStorage(storageType: 'my_custom_store');
custom.reportWrite('key', 'value');
custom.reportRead('key', 'value');
custom.reportDelete('key');
custom.reportClear();

// Or in one call; operation is read, write, delete or clear
DevConnect.reportStorageOperation(storageType: 'file_cache', key: 'user:1', value: {'name': 'Ann'}, operation: 'write');
```

#### Edit from the desktop

The desktop's **Storage → Key-Value** lists, edits, deletes and clears
SharedPreferences (through the [wrapper](#sharedpreferences)). An edit keeps
the type the key holds — `2` typed into a double stays a double, so
`getDouble` still works; a value that doesn't fit the type is refused. For
any other store, register an adapter:

```dart
DevConnect.registerStorage('hive:settings', DevConnectStorageAdapter(
  getAll: () => box.toMap().map((k, v) => MapEntry('$k', v)),
  set: box.put,
  remove: box.delete,
  clear: box.clear,
));
```

### Database

Drift and Isar report their queries with the code below. Realm, ObjectBox,
Floor and sqflite have reporters under [Storage](#storage), and any SQLite
database (sqflite, drift…) can be browsed from the desktop.

#### Drift

Every statement, through a drift `QueryInterceptor`:

```dart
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
```

#### Isar

```dart
final isarReporter = DevConnect.isarReporter();
final users = await isar.users.where().findAll();
isarReporter.reportQuery('User', filter: 'where().findAll()', resultCount: users.length);

// Or wrap Isar calls (putAsync, queryAsync, deleteAsync for async blocks)
final iw = DevConnect.isarWrapper();
await iw.putAsync('users', () => isar.writeTxn(() => isar.users.put(user)));
final all = await iw.queryAsync('users', () => isar.users.where().findAll());
```

#### Browse from the desktop

Let the desktop's **Database** page browse your SQLite tables and run SQL:

```dart
DevConnect.registerDatabase('app.db', db.rawQuery); // sqflite
```

Any `Future<List<Map<String, Object?>>> Function(String sql)` works (drift:
`(sql) async => [for (final r in await db.customSelect(sql).get()) r.data]`).
Results are capped at 1,000 rows.

### Errors and crashes

Uncaught errors are captured on their own (`autoError`, on by default):
framework errors (`FlutterError.onError`) and uncaught async errors
(`PlatformDispatcher.onError`), each with its stack trace on the desktop's
**Errors** page. Your own handlers (Crashlytics, Sentry…) keep working:
errors are handed on to them, and handlers set later in `main` are wrapped
once the first frame is out, so DevConnect still sees what they catch.

#### Native crashes

The SDK is a small Flutter plugin that also reports crashes the OS
recorded, as `client:crash` events on the **Errors** page:

- **Android 11+**: on start, the app's exits since the last launch by a
  Java/Kotlin crash, a native crash or an ANR (`ApplicationExitInfo`), with
  the ANR's thread dump or the readable part of a native tombstone (Android
  12+) as the stack trace.
- **iOS 14+**: the crash diagnostics MetricKit delivers (usually on the next
  launch; none while the Xcode debugger is attached), with their call stack
  tree.

Nothing runs natively until DevConnect starts, so release builds stay
untouched. macOS, Windows and Linux have no native side.

### Performance

With `autoPerformance` (on by default) the desktop's **Perf** page fills in
on its own: FPS (over the time frames were drawn, so an idle screen doesn't
read as a slow one), frame build and raster times, jank frames, CPU,
memory, threads (Android) and startup time. Report your own metrics too; a
type the desktop doesn't know shows as custom, named by its `label`:

```dart
DevConnect.reportPerformanceMetric(metricType: 'fps', value: 58.5, label: 'Main Thread FPS');
DevConnect.reportPerformanceMetric(metricType: 'image_decode_ms', value: 12, label: 'Image decode');
```

### Memory leaks

The leak detector (`autoMemoryLeak`, on by default) watches the process's
memory (RSS): after a 30 s settle, memory that rises on every one of 10
samples (100 s) by more than 20 MB is reported once to the desktop's
**Leaks** page, and again only after another 20 MB. Report your own:

```dart
DevConnect.reportMemoryLeak(
  leakType: 'growing_collection',
  objectName: 'imageCache',
  detail: 'Map grows without bound: 15,200 entries, expected under 500',
  severity: 'critical', // info, warning (default) or critical
  retainedSizeBytes: 48000000,
);
```

### Benchmark

With `autoBenchmark` (on by default) the desktop's **Bench** page times the
app's startup (Dart VM initialized, first frame, fully interactive) and each
stay in the background. Time your own flows step by step:

```dart
DevConnect.benchmarkStart('loadHome');
await fetchUser();
DevConnect.benchmarkStep('loadHome');
await fetchPosts();
DevConnect.benchmarkStop('loadHome');
```

### Display

Send any value to watch on the desktop's **Display** page; each call adds a
snapshot:

```dart
DevConnect.display(
  'Feature Flags',
  value: {'newCheckout': true, 'wishlist': false},
  preview: 'newCheckout on · wishlist off',
);
```

### Async operations

Report the start and the end of async work; the desktop's **Async** page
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

### Custom commands

```dart
DevConnect.registerCommand('clearCache', (args) {
  return {'cleared': true};
});
```

Registered commands show up on the desktop's **Commands** page, where you
run them with optional JSON args and see what they return (async handlers
are awaited; a throw shows as the error).

### Layout inspector

Nothing to set up: the desktop's **Layout** page captures a screenshot and
the widget tree, with each widget's bounds, properties and padding. Click
**Capture** whenever you want the current screen;
[the desktop guide](https://github.com/ridelinktechs/devconnect-manage-kit/blob/main/docs/guide.md#layout-inspector)
covers picking elements, zooming and measuring.

> [!NOTE]
> What text fields hold is never sent (an obscured field's controller shows
> as `••••`), and there is no screenshot while a password field is on
> screen or the window has `FLAG_SECURE`.

### Desktop commands

#### Hot reload and hot restart

Since **1.0.5**, the desktop can hot reload (`server:reload`) or hot
restart (`server:hot_restart`) the app. Both default to
`WidgetsBinding.reassembleApplication`, the same path `flutter run -r` uses
for hot reload outside the IDE. The default rebuilds every widget and keeps
state, but doesn't load code edits: use your IDE's hot reload for those.

```dart
// Optional: wipe in-memory caches before the reload. A handler of your own
// replaces the default, so reassemble yourself.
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

> [!NOTE]
> Works in debug builds only; in production it does nothing.

#### Deep links and network conditions

- **Open a deep link:** the SDK hands the URL to the app the way the engine
  delivers a deep link, so the app's `Router` (or `Navigator`'s
  `onGenerateRoute`) routes it.
- **Network conditions** (in the **Network** toolbar): adds latency to
  every request through `HttpOverrides`, or fails them like a dead network
  (**Offline**). DevConnect's own connection keeps working.

#### How commands are answered

Every command the desktop sends gets an answer carrying its id: its result
(layout, database, storage, custom command), `client:command_ack`, or
`client:command_rejected` with the reason, so the desktop can tell a
command that failed from one that went through:

| Reason | When |
| --- | --- |
| `not_paired` | The session isn't trusted (Wi-Fi without `pairingCode`): every command is refused |
| `no_handler` | Nothing in the app handles it: no `onStateRestore` or `onReduxDispatch`, an unknown custom command, no storage registered |
| `unsupported` | The SDK doesn't know the command |
| `body_unavailable` | A replay of a request whose body the app no longer has and the desktop only shows cut |
| `error: …` | The command failed, or the app's handler threw |

Messages over 256 KB go out in pieces the desktop acknowledges one by one.

## Production safety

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

> [!WARNING]
> Don't turn DevConnect on in a build you ship: it sends requests, headers
> and bodies to the desktop. Never pass `allowInRelease: true` there.

## Troubleshooting

- **Nothing reaches the desktop.** Run a debug build (profile and release
  are off unless `allowInRelease`), and check that the desktop's server is
  running: its All Events header shows the port. If you changed the port,
  pass the same `port`. `DevConnect.isConnected` tells you whether the app
  got through.
- **The Android emulator or a device on USB doesn't connect.** An emulator
  reaches the desktop at `10.0.2.2` with no setup. On USB,
  `adb reverse tcp:9090 tcp:9090` lasts until the cable is unplugged; run it
  again, or click **Run ADB Reverse** in the desktop's
  **Settings → Connection**.
- **An iPhone, iPad or macOS app doesn't connect.** Check
  [Requirements](#requirements): an iOS device needs
  `NSLocalNetworkUsageDescription` and Local Network access
  (**Settings → Privacy & Security → Local Network**), a macOS app the
  `network.client` entitlement.
- **A device on Wi-Fi doesn't connect.** It has to reach the desktop's
  network; guest and office networks often keep devices apart, so use USB
  or pass the desktop's IP as `host`. Let DevConnect through the desktop's
  firewall (TCP 9090).
- **`DevConnect: <host> failed the pairing check`.** The code doesn't match
  the desktop's, for example after **Regenerate**. Copy it again from
  **Settings → Connection**; the app skips that desktop until it restarts.
- **Headers show `[REDACTED]` and desktop commands are refused.** The phone
  is on Wi-Fi without `pairingCode` ([Trust and masked data](#trust-and-masked-data)).
- **Requests are missing.** Requests made natively (Firebase SDKs,
  `cronet_http`) aren't on `dart:io`; report them by hand
  ([Other clients](#other-clients)). If your app sets its own
  `HttpOverrides.global`, set it before `initAndRunApp` (or `init`):
  DevConnect wraps the one already set, while one set later replaces
  DevConnect's.
- **Logs are missing.** `print` and `debugPrint` are captured inside the
  zone `initAndRunApp` (or `DevConnect.runZoned`) runs your app in; prints
  made before it or in another isolate aren't.
- **A crash doesn't show.** Dart errors show as they happen while
  `autoError` is on. A native crash shows on a later launch: Android 11+
  reports it on the next start; on iOS 14+ MetricKit delivers it, usually on
  the next launch, and none while the Xcode debugger is attached, so launch
  the app without it. macOS, Windows and Linux report no native crashes.

## Links

- [Download the desktop app](https://github.com/ridelinktechs/devconnect-manage-kit#download)
- [Desktop guide](https://github.com/ridelinktechs/devconnect-manage-kit/blob/main/docs/guide.md)
- [Changelog](https://github.com/ridelinktechs/devconnect-manage-kit/blob/main/client_sdks/devconnect_flutter/CHANGELOG.md)
- [Source code](https://github.com/ridelinktechs/devconnect-manage-kit/tree/main/client_sdks/devconnect_flutter)
- [Report an issue](https://github.com/ridelinktechs/devconnect-manage-kit/issues)

## License

MIT. See [LICENSE](https://github.com/ridelinktechs/devconnect-manage-kit/blob/main/LICENSE).
