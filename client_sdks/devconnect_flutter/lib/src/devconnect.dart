import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'devconnect_client.dart';
import 'core/devconnect_setup.dart';
import 'plugins/error_monitor.dart' as error_monitor;
import 'storage_adapter.dart';
import 'interceptors/network/dio_interceptor.dart';
import 'interceptors/network/getx_interceptor.dart';
import 'interceptors/network/http_client_interceptor.dart';
import 'interceptors/logging/log_interceptor.dart';
import 'interceptors/logging/loggy_interceptor.dart';
import 'interceptors/navigation/navigation_observer.dart';
import 'reporters/storage/drift_reporter.dart';
import 'reporters/storage/isar_reporter.dart';
import 'reporters/logging/log_reporter.dart';
import 'reporters/storage/mmkv_reporter.dart';
import 'reporters/storage/secure_storage_reporter.dart';
import 'reporters/state/signals_observer.dart';
import 'reporters/storage/storage_reporter.dart';
import 'wrappers/database/isar_wrapper.dart';
import 'wrappers/database/realm_wrapper.dart';
// Round 2-5 additions — auto-wired lazily by static helpers below.
import 'interceptors/state/bloc/devconnect_bloc_observer.dart' as bloc_helper;
import 'interceptors/state/provider/provider_tree_walker.dart' as provider_helper;
import 'interceptors/network/graphql/devconnect_link.dart' as graphql_helper;
import 'interceptors/network/websocket/devconnect_websocket.dart' as ws_helper;
import 'interceptors/network/mock_server_interceptor.dart' as mock_helper;
import 'interceptors/network/grpc/devconnect_grpc.dart' as grpc_helper;

/// DevConnect Flutter SDK - Main entry point.
///
/// ## Minimal setup (captures ALL HTTP + ALL developer logs):
/// ```dart
/// void main() async {
///   await DevConnect.initAndRunApp(
///     appName: 'MyApp',
///     runApp: () async => runApp(const MyApp()),
///   );
/// }
/// ```
///
/// ## Or manual setup (init and runApp in the same zone):
/// ```dart
/// void main() {
///   DevConnect.runZoned(() async {
///     await DevConnect.init(appName: 'MyApp');
///     HttpOverrides.global = DevConnect.httpOverrides();
///     runApp(const MyApp());
///   });
/// }
/// ```
class DevConnect {
  DevConnect._();

  static DevConnectClient get client => DevConnectClient.instance;
  static DevConnectClient? get clientSafe => DevConnectClient.instanceSafe;
  static Future<void>? _initFuture;

  /// True if the SDK is on and its client exists.
  static bool get _active => DevConnectClient.enabled && clientSafe != null;

  /// Registrations made before the client exists, applied once it does.
  static final _pending = <void Function(DevConnectClient client)>[];

  static void _whenReady(void Function(DevConnectClient client) apply) {
    if (!DevConnectClient.enabled) return;
    final client = clientSafe;
    client == null ? _pending.add(apply) : apply(client);
  }

  /// Whether to run at all: [enabled] (default true), and only in debug
  /// builds unless [allowInRelease].
  static bool _shouldRun(bool? enabled, bool allowInRelease) =>
      (enabled ?? true) && (kDebugMode || allowInRelease);

  /// One-line setup that wraps your runApp call.
  ///
  /// ```dart
  /// void main() async {
  ///   await DevConnect.initAndRunApp(
  ///     appName: 'MyApp',
  ///     runApp: () => runApp(const MyApp()),
  ///   );
  /// }
  /// ```
  ///
  /// This single call:
  /// - Connects to DevConnect desktop
  /// - Intercepts ALL HTTP (http, Dio, Chopper, GraphQL, OAuth2...)
  /// - Captures print(), debugPrint(), log() from dart:developer
  /// - Does NOT capture framework/system logs, only YOUR code's print statements
  ///
  /// It runs [runApp] inside its log zone; put the app's own setup
  /// (Firebase, prefs…) in [runApp] too. Errors thrown by [runApp] reach
  /// the caller. The other parameters are those of [init].
  static Future<void> initAndRunApp({
    required String appName,
    required Future<void> Function() runApp,
    String appVersion = '1.0.0',
    String? versionCode,
    String? host,
    int port = 9090,
    bool auto_ = true,
    bool? enabled,
    bool allowInRelease = false,
    String? pairingCode,
    int maxBodyBytes = 256 * 1024,
    int breakpointTimeoutMs = 60000,
    bool autoInterceptHttp = true,
    bool autoInterceptLogs = true,
    /// Auto-start performance monitoring (default: true)
    bool autoPerformance = true,
    /// Auto-start memory leak detection (default: true)
    bool autoMemoryLeak = true,
    /// Auto-start app benchmark (default: true)
    bool autoBenchmark = true,
    /// Auto-start error monitoring (default: true)
    bool autoError = true,
  }) async {
    // Production kill-switch: completely no-op in release builds.
    if (!_shouldRun(enabled, allowInRelease)) {
      DevConnectClient.enabled = false;
      WidgetsFlutterBinding.ensureInitialized();
      await runApp();
      return;
    }
    DevConnectClient.enabled = true;

    Future<void> start() async {
      WidgetsFlutterBinding.ensureInitialized();
      if (autoError) error_monitor.startErrorMonitor();
      await init(
        appName: appName,
        appVersion: appVersion,
        versionCode: versionCode,
        host: host,
        port: port,
        auto_: auto_,
        allowInRelease: allowInRelease,
        pairingCode: pairingCode,
        maxBodyBytes: maxBodyBytes,
        breakpointTimeoutMs: breakpointTimeoutMs,
        autoPerformance: autoPerformance,
        autoMemoryLeak: autoMemoryLeak,
        autoBenchmark: autoBenchmark,
        autoError: autoError,
      );
      // Intercept ALL HTTP traffic globally
      if (autoInterceptHttp) {
        HttpOverrides.global = DevConnectHttpOverrides();
      }
      await runApp();
    }

    await (autoInterceptLogs ? DevConnectLogInterceptor.runZoned(start) : start());
  }

  /// Initialize DevConnect and connect to desktop app.
  ///
  /// [host] - Desktop IP. Leave null for auto-detect; an explicit host is
  /// never replaced by discovery.
  /// [auto_] - Auto-detect host if [host] is null (default: true).
  /// [enabled] - false turns DevConnect off (pass `kDebugMode` to be explicit).
  /// [allowInRelease] - let it run in profile and release builds too; it
  /// stays off there otherwise, whatever [enabled] says.
  /// [pairingCode] - the desktop's code (Settings › Connection), for
  /// devices that reach it over Wi-Fi: the app then talks only to a desktop
  /// that proves it knows the code. Without one, a Wi-Fi desktop can't run
  /// commands and sees credentials masked.
  /// [maxBodyBytes] - text bodies past this are cut (`bodyTruncated`).
  /// [breakpointTimeoutMs] - how long a request waits at a desktop
  /// breakpoint before it goes on unchanged.
  static Future<void> init({
    required String appName,
    String appVersion = '1.0.0',
    String? versionCode,
    String? host,
    int port = 9090,
    String platform = 'flutter',
    bool auto_ = true,
    bool? enabled,
    bool allowInRelease = false,
    String? pairingCode,
    int maxBodyBytes = 256 * 1024,
    int breakpointTimeoutMs = 60000,
    /// Auto-start performance monitoring (default: true)
    bool autoPerformance = true,
    /// Auto-start memory leak detection (default: true)
    bool autoMemoryLeak = true,
    /// Auto-start app benchmark (default: true)
    bool autoBenchmark = true,
    /// Report uncaught errors and the crashes the OS recorded (default: true)
    bool autoError = true,
  }) {
    // Production kill-switch: no-op in release builds by default.
    if (!_shouldRun(enabled, allowInRelease)) {
      DevConnectClient.enabled = false;
      _pending.clear();
      return Future.value();
    }
    return _initFuture ??= () async {
      DevConnectClient.enabled = true;
      DevConnectClient.maxBodyBytes = maxBodyBytes;
      DevConnectClient.breakpointTimeoutMs = breakpointTimeoutMs;
      // The monitors and the client use the binding: init may come first in main.
      WidgetsFlutterBinding.ensureInitialized();
      if (autoError) error_monitor.startErrorMonitor();
      final client = await DevConnectClient.init(
        host: host,
        port: port,
        appName: appName,
        appVersion: appVersion,
        versionCode: versionCode,
        platform: platform,
        auto_: auto_,
        pairingCode: pairingCode,
      );
      for (final apply in _pending) {
        apply(client);
      }
      _pending.clear();
      startPlugins(
        autoPerformance: autoPerformance,
        autoMemoryLeak: autoMemoryLeak,
        autoBenchmark: autoBenchmark,
      );
    }();
  }

  /// Run a callback in a Zone that captures print() and debugPrint().
  ///
  /// Only captures developer-placed print statements, NOT framework logs.
  /// Runs [body] as is while DevConnect is off.
  ///
  /// ```dart
  /// DevConnect.runZoned(() {
  ///   runApp(const MyApp());
  /// });
  /// ```
  static R runZoned<R>(R Function() body) {
    if (!DevConnectClient.enabled) return body();
    return DevConnectLogInterceptor.runZoned(body);
  }

  // ---- HTTP Interceptors ----

  /// Global HttpOverrides - intercepts ALL HTTP in the entire app.
  ///
  /// Captures: http package, Dio, Chopper, Retrofit, GraphQL (graphql_flutter,
  /// ferry, artemis), Firebase REST, OAuth2, image loading, gRPC-web, and ANY
  /// library that uses dart:io HttpClient under the hood.
  ///
  /// ```dart
  /// HttpOverrides.global = DevConnect.httpOverrides();
  /// ```
  static DevConnectHttpOverrides httpOverrides() =>
      DevConnectHttpOverrides();

  /// Dio-specific interceptor for granular control.
  ///
  /// Use this if you want to intercept only specific Dio instances
  /// instead of all HTTP globally. Pass Dio's `Response.new` as
  /// [responseFactory] to let desktop mock rules answer requests, and
  /// `DioException.new` as [errorFactory] so a breakpoint can abort one.
  ///
  /// ```dart
  /// final dc = DevConnect.dioInterceptor(
  ///     responseFactory: Response.new, errorFactory: DioException.new);
  /// dio.interceptors.add(InterceptorsWrapper(
  ///     onRequest: dc.onRequest, onResponse: dc.onResponse, onError: dc.onError));
  /// ```
  static DevConnectDioInterceptor dioInterceptor(
          {Function? responseFactory, Function? errorFactory}) =>
      DevConnectDioInterceptor(
          responseFactory: responseFactory, errorFactory: errorFactory);

  // ---- Navigation ----

  static DevConnectNavigationObserver navigationObserver() =>
      DevConnectNavigationObserver();

  // ---- Logging ----

  static DevConnectLogger logger([String? tag]) =>
      DevConnectLogger(tag: tag);

  static void log(String message,
      {String? tag, Map<String, dynamic>? metadata}) {
    if (!_active) return;
    client.log(message, tag: tag, metadata: metadata);
  }

  static void debug(String message,
      {String? tag, Map<String, dynamic>? metadata}) {
    if (!_active) return;
    client.debug(message, tag: tag, metadata: metadata);
  }

  static void warn(String message,
      {String? tag, Map<String, dynamic>? metadata}) {
    if (!_active) return;
    client.warn(message, tag: tag, metadata: metadata);
  }

  static void error(String message,
      {String? tag, String? stackTrace, Map<String, dynamic>? metadata}) {
    if (!_active) return;
    client.error(message,
        tag: tag, stackTrace: stackTrace, metadata: metadata);
  }

  // ---- GetX / GetConnect ----

  /// GetConnect request modifier that captures outgoing HTTP requests.
  ///
  /// ```dart
  /// httpClient.addRequestModifier(DevConnect.getConnectModifier());
  /// ```
  static dynamic Function(dynamic) getConnectModifier() =>
      DevConnectGetConnectInterceptor().requestModifier();

  /// GetConnect response modifier that captures HTTP responses.
  ///
  /// ```dart
  /// httpClient.addResponseModifier(DevConnect.getConnectResponseModifier());
  /// ```
  static dynamic Function(dynamic, dynamic) getConnectResponseModifier() =>
      DevConnectGetConnectInterceptor().responseModifier();

  /// Returns a GetConnect interceptor instance for full control.
  ///
  /// ```dart
  /// final interceptor = DevConnect.getConnectInterceptor();
  /// httpClient.addRequestModifier(interceptor.requestModifier());
  /// httpClient.addResponseModifier(interceptor.responseModifier());
  /// ```
  static DevConnectGetConnectInterceptor getConnectInterceptor() =>
      DevConnectGetConnectInterceptor();

  // ---- Storage ----

  static DevConnectStorage sharedPreferencesReporter() =>
      const DevConnectStorage(storageType: 'shared_preferences');

  static DevConnectStorage hiveReporter() =>
      const DevConnectStorage(storageType: 'hive');

  /// Reporter for Realm database operations.
  ///
  /// ```dart
  /// final reporter = DevConnect.realmReporter();
  /// reporter.reportWrite('User', {'name': 'John', 'age': 25});
  /// reporter.reportRead('User', results);
  /// reporter.reportDelete('User');
  /// ```
  static DevConnectStorage realmReporter() =>
      const DevConnectStorage(storageType: 'realm');

  /// Reporter for ObjectBox database operations.
  static DevConnectStorage objectBoxReporter() =>
      const DevConnectStorage(storageType: 'objectbox');

  /// Reporter for Floor database operations (ORM on SQLite).
  static DevConnectStorage floorReporter() =>
      const DevConnectStorage(storageType: 'floor');

  /// Reporter for Sembast NoSQL database operations.
  static DevConnectStorage sembastReporter() =>
      const DevConnectStorage(storageType: 'sembast');

  /// Reporter for sqflite database operations.
  static DevConnectStorage sqfliteReporter() =>
      const DevConnectStorage(storageType: 'sqflite');

  /// Reporter for flutter_secure_storage read/write/delete operations.
  ///
  /// Values are masked by default for security.
  ///
  /// ```dart
  /// final reporter = DevConnect.secureStorageReporter();
  /// reporter.reportWrite('token', value: 'abc123');
  /// reporter.reportRead('token', value: token);
  /// reporter.reportDelete('token');
  /// ```
  static DevConnectSecureStorageReporter secureStorageReporter(
          {bool maskValues = true}) =>
      DevConnectSecureStorageReporter(maskValues: maskValues);

  /// Reporter for MMKV key-value storage operations.
  ///
  /// ```dart
  /// final reporter = DevConnect.mmkvReporter();
  /// reporter.reportWrite('username', value: 'john');
  /// reporter.reportRead('username', value: username);
  /// reporter.reportDelete('username');
  /// ```
  static DevConnectMmkvReporter mmkvReporter({String? mmkvId}) =>
      DevConnectMmkvReporter(mmkvId: mmkvId);

  // ---- Database ----

  /// Reporter for Drift (moor) database queries.
  ///
  /// ```dart
  /// final reporter = DevConnect.driftReporter();
  /// reporter.reportQuery(sql: 'SELECT * FROM users', duration: elapsed);
  /// ```
  static DevConnectDriftReporter driftReporter() =>
      DevConnectDriftReporter();

  /// Not a drift `QueryExecutor` (this package doesn't depend on drift), so
  /// a database can't run on it. Report drift's statements with a drift
  /// `QueryInterceptor` that calls [driftReporter] (README › Database).
  @Deprecated('Not a drift QueryExecutor. Use a drift QueryInterceptor that '
      'calls DevConnect.driftReporter() (README › Database).')
  static DevConnectDriftExecutor driftQueryExecutor(dynamic innerExecutor) =>
      DevConnectDriftExecutor(innerExecutor);

  /// Reporter for Isar database operations.
  ///
  /// ```dart
  /// final reporter = DevConnect.isarReporter();
  /// reporter.reportPut('users', id, data: user.toJson());
  /// reporter.reportQuery('users', filter: 'where().findAll()', resultCount: 10);
  /// reporter.reportDelete('users', 42);
  /// ```
  static DevConnectIsarReporter isarReporter() =>
      DevConnectIsarReporter();

  /// Auto-reporting wrapper for Isar database operations.
  ///
  /// ```dart
  /// final isarWrapper = DevConnect.isarWrapper();
  /// final id = isarWrapper.put('users', () => isar.users.put(user));
  /// final users = isarWrapper.query('users', () => isar.users.where().findAll());
  /// isarWrapper.delete('users', () => isar.users.delete(42), id: 42);
  /// ```
  static DevConnectIsar isarWrapper() =>
      DevConnectIsar.wrap(null);

  /// Auto-reporting wrapper for Realm database operations.
  ///
  /// ```dart
  /// final realmWrapper = DevConnect.realmWrapper();
  /// realmWrapper.write('User', () { realm.add(User('John')); });
  /// final users = realmWrapper.query('User', () => realm.all<User>().toList());
  /// realmWrapper.delete('User', () { realm.delete(user); });
  /// ```
  static DevConnectRealm realmWrapper() =>
      DevConnectRealm.wrap(null);

  // ---- State Management ----

  /// Observer for signals / flutter_signals that reports signal value changes.
  ///
  /// ```dart
  /// final observer = DevConnect.signalsObserver();
  /// observer.reportChange('counter', newValue: counter.value);
  /// // Or auto-observe:
  /// observer.observe('counter', counter);
  /// ```
  static DevConnectSignalsObserver signalsObserver() =>
      DevConnectSignalsObserver();

  static void reportStateChange({
    required String stateManager,
    required String action,
    Map<String, dynamic>? previousState,
    Map<String, dynamic>? nextState,
    List<Map<String, dynamic>>? diff,
  }) {
    if (!_active) return;
    client.reportStateChange(
      stateManager: stateManager,
      action: action,
      previousState: previousState,
      nextState: nextState,
      diff: diff,
    );
  }

  // ---- Performance ----

  static void reportPerformanceMetric({
    required String metricType,
    required double value,
    String? label,
    Map<String, dynamic>? metadata,
  }) {
    if (!_active) return;
    client.reportPerformanceMetric(
      metricType: metricType,
      value: value,
      label: label,
      metadata: metadata,
    );
  }

  static void reportMemoryLeak({
    required String leakType,
    required String objectName,
    required String detail,
    String severity = 'warning',
    String? stackTrace,
    int? retainedSizeBytes,
    Map<String, dynamic>? metadata,
  }) {
    if (!_active) return;
    client.reportMemoryLeak(
      leakType: leakType,
      objectName: objectName,
      detail: detail,
      severity: severity,
      stackTrace: stackTrace,
      retainedSizeBytes: retainedSizeBytes,
      metadata: metadata,
    );
  }

  // ---- Connection ----

  /// Check if currently connected to DevConnect desktop.
  static bool get isConnected => clientSafe?.isConnected ?? false;

  /// Disconnect from DevConnect desktop.
  static Future<void> disconnect() async {
    await clientSafe?.disconnect();
  }

  // ---- Storage ----

  /// Report a storage operation (read/write/delete).
  ///
  /// ```dart
  /// DevConnect.reportStorageOperation(
  ///   storageType: 'shared_preferences',
  ///   key: 'theme',
  ///   value: 'dark',
  ///   operation: 'write',
  /// );
  /// ```
  static void reportStorageOperation({
    required String storageType,
    required String key,
    dynamic value,
    required String operation,
  }) {
    if (!_active) return;
    client.reportStorageOperation(
      storageType: storageType,
      key: key,
      value: value,
      operation: operation,
    );
  }

  // ---- State Snapshot ----

  /// Send a full state snapshot to desktop (for saving/restoring later).
  ///
  /// ```dart
  /// DevConnect.sendStateSnapshot(
  ///   stateManager: 'riverpod',
  ///   state: {'counter': 42, 'user': userMap},
  /// );
  /// ```
  static void sendStateSnapshot({
    required String stateManager,
    required Map<String, dynamic> state,
  }) {
    if (!_active) return;
    client.sendStateSnapshot(stateManager: stateManager, state: state);
  }

  /// Set handler for state restore from desktop.
  ///
  /// ```dart
  /// DevConnect.onStateRestore = (state) {
  ///   ref.read(appStateProvider.notifier).restore(state);
  /// };
  /// ```
  static set onStateRestore(void Function(Map<String, dynamic> state)? handler) =>
      _whenReady((client) => client.onStateRestore = handler);

  /// Set handler for the actions the desktop sends from State Inspector ›
  /// Controls › Dispatch action.
  ///
  /// ```dart
  /// DevConnect.onReduxDispatch = (action) => store.dispatch(action);
  /// ```
  static set onReduxDispatch(
    void Function(Map<String, dynamic> action)? handler,
  ) =>
      _whenReady((client) => client.onReduxDispatch = handler);

  /// Set custom handler for "reload" requests from the desktop.
  ///
  /// By default, the SDK calls [WidgetsBinding.reassembleApplication] — which
  /// triggers a full widget rebuild (the same mechanism `flutter run -r`
  /// uses for hot-reload outside the IDE). Override this when you need
  /// finer control, e.g. to wipe in-memory caches before the rebuild:
  ///
  /// ```dart
  /// DevConnect.onReloadRequest = () {
  ///   cache.clear();
  ///   // default reassemble is *not* called when you set a custom handler
  ///   WidgetsBinding.instance.reassembleApplication();
  /// };
  /// ```
  static set onReloadRequest(void Function()? handler) =>
      _whenReady((client) => client.onReloadRequest = handler);

  /// Set custom handler for "hot restart" requests from the desktop
  /// (`server:hot_restart`, the state-resetting sibling of
  /// [onReloadRequest]).
  ///
  /// The default calls [WidgetsBinding.reassembleApplication] (Flutter
  /// offers no public kill-and-relaunch API), which keeps state. For a
  /// real reset, remount the root widget under a new key:
  ///
  /// ```dart
  /// final appKey = ValueNotifier<Key>(UniqueKey());
  ///
  /// runApp(ValueListenableBuilder<Key>(
  ///   valueListenable: appKey,
  ///   builder: (_, key, __) => MyApp(key: key),
  /// ));
  /// DevConnect.onHotRestartRequest = () => appKey.value = UniqueKey();
  /// ```
  static set onHotRestartRequest(void Function()? handler) =>
      _whenReady((client) => client.onHotRestartRequest = handler);

  // ---- Benchmark ----

  /// Start a benchmark timer.
  ///
  /// ```dart
  /// DevConnect.benchmarkStart('loadUserData');
  /// await fetchUser();
  /// DevConnect.benchmarkStep('loadUserData');
  /// await fetchPosts();
  /// DevConnect.benchmarkStop('loadUserData');
  /// ```
  static void benchmarkStart(String title) {
    if (!_active) return;
    client.benchmarkStart(title);
  }

  static void benchmarkStep(String title) {
    if (!_active) return;
    client.benchmarkStep(title);
  }

  static void benchmarkStop(String title) {
    if (!_active) return;
    client.benchmarkStop(title);
  }

  // ---- Custom Commands ----

  /// Register a custom command that desktop can trigger.
  ///
  /// ```dart
  /// DevConnect.registerCommand('clearCache', (args) {
  ///   prefs.clear();
  ///   return {'success': true};
  /// });
  /// ```
  static void registerCommand(
    String name,
    dynamic Function(Map<String, dynamic>?) handler,
  ) =>
      _whenReady((client) => client.registerCommand(name, handler));

  // ---- Storage ----

  /// Lets the desktop's Storage tab list, edit, delete and clear a
  /// key-value store. `DevConnectSharedPreferences.wrap` registers its own;
  /// call this for any other store:
  ///
  /// ```dart
  /// DevConnect.registerStorage('hive:settings', DevConnectStorageAdapter(
  ///   getAll: () => box.toMap().map((k, v) => MapEntry('$k', v)),
  ///   set: box.put,
  ///   remove: box.delete,
  ///   clear: box.clear,
  /// ));
  /// ```
  static void registerStorage(
    String storageType,
    DevConnectStorageAdapter adapter,
  ) =>
      DevConnectClient.registerStorage(storageType, adapter);

  // ---- Database ----

  /// Lets the desktop's Database tab browse and query a SQLite database.
  /// [query] runs one SQL statement and returns its rows — `db.rawQuery`
  /// with sqflite:
  ///
  /// ```dart
  /// DevConnect.registerDatabase('app.db', db.rawQuery);
  /// // drift:
  /// DevConnect.registerDatabase('app', (sql) async =>
  ///     [for (final r in await db.customSelect(sql).get()) r.data]);
  /// ```
  static void registerDatabase(
    String name,
    Future<List<Map<String, Object?>>> Function(String sql) query,
  ) =>
      _whenReady((client) => client.registerDatabase(name, query));

  // ---- Network (manual) ----

  /// Manually report a network request start.
  /// Useful when auto-interception is not used.
  static void reportNetworkStart({
    required String requestId,
    required String method,
    required String url,
    Map<String, String>? headers,
    dynamic body,
  }) {
    if (!_active) return;
    client.reportNetworkStart(
      requestId: requestId,
      method: method,
      url: url,
      headers: headers,
      body: body,
    );
  }

  /// Manually report a network request completion.
  static void reportNetworkComplete({
    required String requestId,
    required String method,
    required String url,
    required int statusCode,
    required int startTime,
    Map<String, dynamic>? requestHeaders,
    Map<String, dynamic>? responseHeaders,
    dynamic requestBody,
    dynamic responseBody,
    String? error,
  }) {
    if (!_active) return;
    client.reportNetworkComplete(
      requestId: requestId,
      method: method,
      url: url,
      statusCode: statusCode,
      startTime: startTime,
      requestHeaders: requestHeaders,
      responseHeaders: responseHeaders,
      requestBody: requestBody,
      responseBody: responseBody,
      error: error,
    );
  }

  // ---- Custom Display ----

  /// Send a custom display value to DevConnect desktop.
  static void display(
    String name, {
    dynamic value,
    String? preview,
    String? image,
    Map<String, dynamic>? metadata,
  }) {
    if (!_active) return;
    client.display(name,
        value: value,
        preview: preview,
        image: image,
        metadata: metadata);
  }

  // ---- Async Operations ----

  /// Report an async operation (saga step, background task, etc.).
  static void reportAsyncOperation({
    required String operationType,
    required String description,
    required String status,
    int? duration,
    String? sagaName,
    String? error,
    dynamic result,
    Map<String, dynamic>? metadata,
  }) {
    if (!_active) return;
    client.reportAsyncOperation(
      operationType: operationType,
      description: description,
      status: status,
      duration: duration,
      sagaName: sagaName,
      error: error,
      result: result,
      metadata: metadata,
    );
  }

  // ---- Loggy ----

  /// Returns a LoggyPrinter-compatible printer that sends logs to DevConnect.
  ///
  /// ```dart
  /// Loggy.initLoggy(
  ///   logPrinter: DevConnect.loggyPrinter(),
  /// );
  /// ```
  ///
  /// Chain with another printer:
  /// ```dart
  /// Loggy.initLoggy(
  ///   logPrinter: DevConnect.loggyPrinter(innerPrinter: const PrettyPrinter()),
  /// );
  /// ```
  static DevConnectLoggyPrinter loggyPrinter({dynamic innerPrinter}) =>
      DevConnectLoggyPrinter(innerPrinter: innerPrinter);

  // ---- Round 2: State auto-discovery (BLoC / Provider) ----

  /// Not a `flutter_bloc` `BlocObserver` (this package doesn't depend on
  /// bloc), so `Bloc.observer` can't take it. Use [reportBlocChange].
  @Deprecated('Not a flutter_bloc BlocObserver. Extend BlocObserver in your '
      'app and call DevConnect.reportBlocChange from onChange.')
  static bloc_helper.DevConnectBlocObserver blocObserver() =>
      bloc_helper.DevConnectBlocObserver();

  /// Reports a single BLoC state change. With `flutter_bloc`, call it from
  /// your app's own observer:
  ///
  /// ```dart
  /// class AppBlocObserver extends BlocObserver {
  ///   @override
  ///   void onChange(BlocBase bloc, Change change) {
  ///     super.onChange(bloc, change);
  ///     DevConnect.reportBlocChange(
  ///       blocName: bloc.runtimeType.toString(),
  ///       fromState: change.currentState.toString(),
  ///       toState: change.nextState.toString(),
  ///     );
  ///   }
  /// }
  ///
  /// Bloc.observer = AppBlocObserver();
  /// ```
  static void reportBlocChange({
    required String blocName,
    required String? fromState,
    required String? toState,
  }) {
    bloc_helper.DevConnectBlocHelper.reportChange(
      blocName: blocName,
      fromState: fromState,
      toState: toState,
    );
  }

  /// Returns the [DevConnectProviderWalker] singleton. Walks the live
  /// `InheritedWidget` tree and reports provider value changes. No hard
  /// dependency on `provider` itself.
  static dynamic providerWalker() => provider_helper.DevConnectProviderWalker.instance;

  /// Manually push a single Provider value snapshot.
  static void reportProviderUpdate({
    required String providerName,
    required Object? previousValue,
    required Object? newValue,
  }) {
    provider_helper.DevConnectProviderHelper.reportUpdate(
      providerName: providerName,
      previousValue: previousValue,
      newValue: newValue,
    );
  }

  // ---- Round 3: Protocol inspectors ----

  /// Returns a `DevConnectLink`, built on this package's own link types
  /// (no `gql_link` dependency). For `graphql_flutter` / ferry, use the
  /// `DevConnectGqlLink` adapter from the README, built on
  /// [reportGraphQLOperation] and [reportGraphQLResponse].
  static dynamic graphqlLink() => graphql_helper.DevConnectLink();

  /// Reports a GraphQL operation (null/empty [operationName] = "anonymous")
  /// and returns its `operationId`. Pass that id to [reportGraphQLResponse]
  /// when the result arrives, or the operation stays pending on the desktop.
  static String reportGraphQLOperation({
    String? operationName,
    required String operationType,
    Map<String, dynamic>? variables,
  }) {
    return graphql_helper.DevConnectGraphQLHelper.reportOperation(
      operationName: operationName,
      operationType: operationType,
      variables: variables,
    );
  }

  /// Completes an operation from [reportGraphQLOperation]: the server's
  /// [data] and [errors] (maps or gql `GraphQLError`s), or [error] for a
  /// transport failure.
  static void reportGraphQLResponse({
    required String operationId,
    String? operation,
    required int latencyMs,
    Map<String, dynamic>? data,
    List<Object?>? errors,
    String? error,
  }) {
    graphql_helper.DevConnectGraphQLHelper.reportResponse(
      operationId: operationId,
      operation: operation,
      latencyMs: latencyMs,
      data: data,
      errors: errors,
      error: error,
    );
  }

  /// Reports a gRPC call (`client:grpc_call_start`) and returns the
  /// function that reports its end: call it once with the `response`, or
  /// the `error`. [path] is `/package.Service/Method` (grpc's
  /// `ClientMethod.path`). The README has a `ClientInterceptor` built on it.
  static grpc_helper.GrpcCallEnd reportGrpcCall(
    String path, {
    Object? request,
    bool requestStreaming = false,
    bool responseStreaming = false,
  }) =>
      grpc_helper.reportGrpcCall(path,
          request: request,
          requestStreaming: requestStreaming,
          responseStreaming: responseStreaming);

  /// Connect to a WebSocket endpoint with DevConnect frame capture.
  static Future<ws_helper.DevConnectWebSocket> websocketConnect(String url,
          {Iterable<String>? protocols, Map<String, dynamic>? headers}) =>
      ws_helper.DevConnectWebSocket.connect(url,
          protocols: protocols, headers: headers);

  /// Wrap an already-connected [dart:io] `WebSocket`.
  static ws_helper.DevConnectWebSocket websocketWrap(
          WebSocket socket, String url) =>
      ws_helper.DevConnectWebSocket.wrap(socket, url);

  /// Push a single WebSocket frame event from a manually-managed socket.
  /// [connectionId] groups one connection's frames (defaults to [url]).
  static void reportWebSocketFrame({
    required String url,
    required String direction,
    required String opcode,
    dynamic payload,
    int? sizeBytes,
    String? connectionId,
  }) {
    ws_helper.DevConnectWebSocketHelper.reportFrame(
      url: url,
      direction: direction,
      opcode: opcode,
      payload: payload,
      sizeBytes: sizeBytes,
      connectionId: connectionId,
    );
  }

  // ---- Round 4: Mock server + source maps ----

  /// Wire the mock server interceptor to the DevConnect message loop
  /// so `server:mock_rules_update` automatically updates the rule list.
  /// Idempotent.
  static void installMockServerInterceptor() {
    mock_helper.installMockServerInterceptor();
  }

  /// Replace the active mock rule list. Pass a JSON list or a list of
  /// [mock_helper.MockRule] objects.
  static void setMockRules(List<dynamic> rules) {
    mock_helper.setMockRules(mock_helper.parseRules(rules));
  }

  /// Look up a matching rule for the given request.
  static dynamic findMockMatch(String method, String url,
      [Map<String, String>? headers]) =>
      mock_helper.findMockMatch(method, url, headers);

  // ---- end ----
}
