import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:uuid/uuid.dart';

import 'core/breakpoints.dart';
import 'core/device_identity.dart';
import 'core/host_discovery.dart';
import 'core/pairing.dart';
import 'core/replay.dart';
import 'layout_inspector.dart';
import 'core/server_commands.dart' as server_commands;
import 'storage_adapter.dart';
import 'version.dart';

part 'core/connection.dart';
part 'core/command_dispatch.dart';

typedef OnConnected = void Function();
typedef OnDisconnected = void Function();

class DevConnectClient {
  static DevConnectClient? _instance;
  static DevConnectClient get instance => _instance!;

  /// Returns instance or null if not yet initialized.
  /// Use this in interceptors/reporters that may run before init().
  static DevConnectClient? get instanceSafe => _instance;

  /// Whether the SDK runs at all: on in debug builds. `DevConnect.init`
  /// turns it off (`enabled: false`) or on in release (`allowInRelease`).
  /// While off nothing is captured or sent, and the interceptors only pass
  /// traffic through.
  static bool get enabled => _enabled;
  static set enabled(bool on) {
    _enabled = on;
    if (!on) _queue.clear();
  }

  static bool _enabled = kDebugMode;

  /// Text bodies past this many bytes are cut and flagged `bodyTruncated`.
  static int maxBodyBytes = 256 * 1024;

  /// How long a request waits at a breakpoint before it goes on unchanged.
  static int breakpointTimeoutMs = 60000;

  /// Which hosts reach a desktop on this machine; tests make one a LAN host.
  @visibleForTesting
  static bool Function(String host) isLoopback = isLoopbackHost;

  /// Desktops (`host|machineId`) that failed the pairing check: skipped
  /// for the rest of the process.
  static final _rejected = <String>{};

  /// Key-value stores the desktop can edit, by storage type. Static: the
  /// storage wrappers may be created before the client.
  static final Map<String, DevConnectStorageAdapter> _storages = {};

  static void registerStorage(
          String storageType, DevConnectStorageAdapter adapter) =>
      _storages[storageType] = adapter;

  /// Desktop-set network conditions, applied by `DevConnectHttpOverrides`.
  static int _latencyMs = 0;
  static bool _offline = false;

  @visibleForTesting
  static void setNetworkConditions({int latencyMs = 0, bool offline = false}) {
    _latencyMs = latencyMs < 0 ? 0 : latencyMs;
    _offline = offline;
  }

  @visibleForTesting
  static Map<String, DevConnectStorageAdapter> get storages =>
      Map.unmodifiable(_storages);

  /// Holds a request back by the desktop-set latency, or fails it the way
  /// an offline device does. DevConnect's own connection is exempt — else
  /// "offline" would cut the desktop off from turning it back on.
  static Future<void> applyNetworkConditions(Uri url) async {
    final self = _instance;
    if (self != null && url.host == self._host && url.port == self._port) {
      return;
    }
    if (_offline) {
      throw const SocketException(
          'Network is unreachable (simulated by DevConnect)');
    }
    if (_latencyMs > 0) {
      await Future<void>.delayed(Duration(milliseconds: _latencyMs));
    }
  }

  /// Messages waiting for a session, oldest first, as `{id, type,
  /// timestamp, payload, correlationId?, size}`. At most 1000 and 5 MB:
  /// past that the oldest go.
  static final List<Map<String, dynamic>> _queue = [];

  /// Messages waiting for a session; tests read what the SDK sent from
  /// here.
  @visibleForTesting
  static List<Map<String, dynamic>> get queuedMessages => _queue;

  /// Send a message safely - queues if init() hasn't completed yet.
  /// Use this instead of instance.xxx() in interceptors/reporters.
  static void safeSend(String type, Map<String, dynamic> payload) {
    if (!enabled) return;
    final inst = _instance;
    if (inst != null) {
      inst._send(type, payload);
    } else {
      _enqueue(_envelope(type, payload));
    }
  }

  WebSocket? _socket;
  StreamSubscription<dynamic>? _subscription;
  String _host;
  final bool _fixedHost;
  final int _port;
  final String _appName;
  final String _appVersion;
  final String? _versionCode;
  final String _deviceName;
  final String _osVersion;
  final String _platform;
  final String? _pairingCode;
  final String _deviceId;

  /// The id the desktop gave this device (`<deviceId>-2` when another
  /// device already claimed [_deviceId]).
  String? _effectiveDeviceId;

  bool _connecting = false;
  bool _closedByUser = false;

  /// The desktop may get events: after the handshake, and after its
  /// pairing proof checked out when a pairing code is set.
  bool _ready = false;

  /// The session may run commands and see credentials: a loopback host, or
  /// a desktop that proved it knows the pairing code.
  bool _trusted = false;

  String _trust = 'none';
  String? _nonce;
  String? _machineId;
  Set<String> _serverCapabilities = const {};
  int? _heartbeatMs;
  DateTime _lastReceived = DateTime.now();
  Timer? _reconnectTimer;
  Timer? _watchdog;
  int _attempt = 0;
  String? _lastGoodHost;
  DateTime? _lastDiscovery;

  /// Long messages going out a `client:chunk` at a time, with their JSON.
  final _big = <(Map<String, dynamic>, String)>[];
  int _bigSent = 0;
  String? _bigId;
  Timer? _chunkTimer;

  OnConnected? onConnected;
  OnDisconnected? onDisconnected;

  /// Called when desktop dispatches a Redux/BLoC action into the app
  void Function(Map<String, dynamic> action)? onReduxDispatch;
  /// Called when desktop restores a state snapshot
  void Function(Map<String, dynamic> state)? onStateRestore;
  /// Called when desktop asks the app to reload itself.
  /// The default implementation uses Flutter's [WidgetsBinding.reassembleApplication]
  /// (the same mechanism `flutter run -r` uses for hot-reload outside the IDE).
  /// Override this to provide a custom reload strategy — e.g. tear down the
  /// navigator and re-run the app — when the default isn't sufficient.
  void Function()? onReloadRequest;
  /// Called when desktop asks the app to perform a *hot restart* (heavier
  /// than [onReloadRequest] — equivalent to killing and re-launching the
  /// app while keeping the Dart isolate alive). See [onHotRestartRequest]
  /// in the public `DevConnect` API for details.
  void Function()? onHotRestartRequest;
  /// Custom command handlers: command name -> handler
  final Map<String, dynamic Function(Map<String, dynamic>?)> _commandHandlers = {};

  /// Databases the desktop's Database tab can query: name -> SQL runner.
  final Map<String, Future<List<Map<String, Object?>>> Function(String sql)>
      _databases = {};

  /// Custom server-message handlers registered by SDK plugins
  /// (e.g. layout inspector, mock server interceptor). Keyed by the
  /// `type` field of the incoming WebSocket message.
  final Map<String, List<void Function(Map<String, dynamic>)>> _serverHandlers = {};

  /// Register a handler for a custom `server:*` message. Multiple
  /// handlers per type are allowed and fire in registration order.
  /// Handlers that throw are swallowed so a buggy plugin cannot break
  /// the message loop.
  void registerServerHandler(
      String type, void Function(Map<String, dynamic> msg) handler) {
    _serverHandlers.putIfAbsent(type, () => []).add(handler);
  }
  /// Active benchmarks
  final Map<String, List<int>> _benchmarks = {}; // title -> [startTime, ...stepTimes]

  /// Whether a session with the desktop is up.
  bool get isConnected => _ready;
  String get deviceId => _effectiveDeviceId ?? _deviceId;
  String get host => _host;
  int get port => _port;

  DevConnectClient._({
    required String host,
    required bool fixedHost,
    required int port,
    required String appName,
    required String appVersion,
    String? versionCode,
    required String deviceName,
    required String deviceId,
    required String osVersion,
    String platform = 'flutter',
    String? pairingCode,
  })  : _host = host,
        _fixedHost = fixedHost,
        _port = port,
        _appName = appName,
        _appVersion = appVersion,
        _versionCode = versionCode,
        _deviceName = deviceName,
        _osVersion = osVersion,
        _platform = platform,
        _pairingCode = pairingCode,
        _deviceId = deviceId;

  /// Initialize DevConnect client.
  ///
  /// [host] - Desktop app IP. Leave null or 'auto' for auto-detection; an
  /// explicit host is never replaced by discovery.
  /// [port] - WebSocket port (default 9090).
  /// [auto_] - If true (default), auto-detect host when [host] is null/'auto';
  /// if false, use the emulator/simulator host (10.0.2.2 or localhost).
  /// [pairingCode] - The desktop's code (Settings › Connection): the app
  /// then talks only to a desktop that proves it knows the code.
  ///
  /// Auto-detection order: the desktop found last time, the emulator / USB
  /// hosts and the desktop's UDP beacon, then the device's own Wi-Fi /24.
  static Future<DevConnectClient> init({
    String? host,
    int port = 9090,
    required String appName,
    String appVersion = '1.0.0',
    String? versionCode,
    String? deviceName,
    String platform = 'flutter',
    bool auto_ = true,
    String? pairingCode,
  }) async {
    final device = await deviceIdentity(appName);
    final fixedHost = host != null && host != 'auto'
        ? host
        : auto_
            ? null
            : Platform.isAndroid
                ? '10.0.2.2'
                : 'localhost';

    final client = _instance = DevConnectClient._(
      host: fixedHost ?? 'auto',
      fixedHost: fixedHost != null,
      port: port,
      appName: appName,
      appVersion: appVersion,
      versionCode: versionCode,
      deviceName: deviceName ?? device.name,
      deviceId: device.id,
      osVersion: device.osVersion,
      platform: platform,
      pairingCode: normalizePairingCode(pairingCode),
    );
    unawaited(client.connect());
    return client;
  }

  /// Connects to the desktop, and keeps reconnecting (with backoff) until
  /// [disconnect].
  Future<void> connect() {
    _closedByUser = false;
    return _connect();
  }

  /// Tells the desktop which custom commands it can run (Commands panel).
  void _announceCommands() {
    _send('client:custom:commands', {'commands': _commandHandlers.keys.toList()});
  }

  void _send(String type, Map<String, dynamic> payload,
      {String? correlationId}) {
    final message = _envelope(type, payload, correlationId);
    _ready ? _transmit(message) : _enqueue(message);
  }

  /// Makes [value] JSON-encodable: maps and lists keep their shape, and
  /// only the values jsonEncode rejects (a DateTime, a custom object)
  /// become strings; an error becomes `{name, message, stack}`. A map or
  /// list met again inside itself becomes `<cycle>`; past 32 levels or
  /// 10,000 values the copy stops with `…`.
  @visibleForTesting
  static dynamic sanitizeForJson(dynamic value, [int depth = 0]) {
    final path = Set<Object>.identity();
    var left = 10000;
    dynamic copy(dynamic value, int depth) {
      if (left-- <= 0) return '…';
      if (value is Map || value is Iterable) {
        if (depth >= 32) return '…';
        if (!path.add(value)) return '<cycle>';
        final out = value is Map
            ? <String, dynamic>{
                for (final e in value.entries.takeWhile((_) => left >= 0))
                  '${e.key}': copy(e.value, depth + 1),
              }
            : [
                for (final v in value.takeWhile((_) => left >= 0))
                  copy(v, depth + 1),
              ];
        path.remove(value);
        return out;
      }
      if (value is Error || value is Exception) {
        return {
          'name': '${value.runtimeType}',
          'message': '$value',
          if (value is Error && value.stackTrace != null)
            'stack': '${value.stackTrace}',
        };
      }
      try {
        jsonEncode(value);
        return value;
      } catch (_) {
        try {
          return value.toString();
        } catch (_) {
          return '<unserializable>';
        }
      }
    }

    return copy(value, depth);
  }

  // --- Safe static API (for interceptors/reporters that may run before init) ---

  static void safeLog(String message, {String? tag, Map<String, dynamic>? metadata}) {
    safeSend('client:log', {
      'level': 'info',
      'message': message,
      if (tag != null) 'tag': tag,
      if (metadata != null) 'metadata': metadata,
    });
  }

  static void safeSendLog({
    required String level,
    required String message,
    String? tag,
    String? stackTrace,
    Map<String, dynamic>? metadata,
  }) {
    safeSend('client:log', {
      'level': level,
      'message': message,
      if (tag != null) 'tag': tag,
      if (stackTrace != null) 'stackTrace': stackTrace,
      if (metadata != null) 'metadata': metadata,
    });
  }

  /// [bodyReplayable] is false when [body] isn't the exact bytes sent (cut,
  /// an image, a placeholder); [replayOf] names the request a desktop replay
  /// sends again.
  static void safeReportNetworkStart({
    required String requestId,
    required String method,
    required String url,
    // `dynamic` (not `String`) so nested Map/List header values can
    // survive — the desktop inspector JSON-encodes them for display.
    // Calling .toString() on a `{apiKey: 'x'}` value would render as
    // `{apiKey: x}` and lose structure.
    Map<String, dynamic>? headers,
    dynamic body,
    int? startTime,
    String? replayOf,
    bool? bodyReplayable,
    bool bodyTruncated = false,
  }) {
    safeSend('client:network:request_start', {
      'requestId': requestId,
      'method': method,
      'url': url,
      'startTime': startTime ?? DateTime.now().millisecondsSinceEpoch,
      if (headers != null) 'requestHeaders': headers,
      if (body != null) 'requestBody': body,
      if (replayOf != null) 'replayOf': replayOf,
      if (bodyReplayable != null) 'bodyReplayable': bodyReplayable,
      if (bodyTruncated) 'bodyTruncated': true,
    });
  }

  static void safeReportNetworkComplete({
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
    bool? bodyReplayable,
    bool bodyTruncated = false,
  }) {
    final now = DateTime.now().millisecondsSinceEpoch;
    safeSend('client:network:request_complete', {
      'requestId': requestId,
      'method': method,
      'url': url,
      'statusCode': statusCode,
      'startTime': startTime,
      'endTime': now,
      'duration': now - startTime,
      if (requestHeaders != null) 'requestHeaders': requestHeaders,
      if (responseHeaders != null) 'responseHeaders': responseHeaders,
      if (requestBody != null) 'requestBody': requestBody,
      if (responseBody != null) 'responseBody': responseBody,
      if (error != null) 'error': error,
      if (bodyReplayable != null) 'bodyReplayable': bodyReplayable,
      if (bodyTruncated) 'bodyTruncated': true,
    });
  }

  static void safeReportStateChange({
    required String stateManager,
    required String action,
    Map<String, dynamic>? previousState,
    Map<String, dynamic>? nextState,
    List<Map<String, dynamic>>? diff,
  }) {
    safeSend('client:state:change', {
      'stateManager': stateManager,
      'action': action,
      if (previousState != null) 'previousState': previousState,
      if (nextState != null) 'nextState': nextState,
      if (diff != null) 'diff': diff,
    });
  }

  static void safeReportStorageOperation({
    required String storageType,
    required String key,
    dynamic value,
    required String operation,
  }) {
    safeSend('client:storage:operation', {
      'storageType': storageType,
      'key': key,
      if (value != null) 'value': value,
      'operation': operation,
    });
  }

  // --- Public API ---

  /// Internal method used by log interceptor.
  void sendLog({
    required String level,
    required String message,
    String? tag,
    String? stackTrace,
    Map<String, dynamic>? metadata,
  }) {
    _send('client:log', {
      'level': level,
      'message': message,
      if (tag != null) 'tag': tag,
      if (stackTrace != null) 'stackTrace': stackTrace,
      if (metadata != null) 'metadata': metadata,
    });
  }

  void log(String message, {String? tag, Map<String, dynamic>? metadata}) {
    _send('client:log', {
      'level': 'info',
      'message': message,
      if (tag != null) 'tag': tag,
      if (metadata != null) 'metadata': metadata,
    });
  }

  void debug(String message, {String? tag, Map<String, dynamic>? metadata}) {
    _send('client:log', {
      'level': 'debug',
      'message': message,
      if (tag != null) 'tag': tag,
      if (metadata != null) 'metadata': metadata,
    });
  }

  void warn(String message, {String? tag, Map<String, dynamic>? metadata}) {
    _send('client:log', {
      'level': 'warn',
      'message': message,
      if (tag != null) 'tag': tag,
      if (metadata != null) 'metadata': metadata,
    });
  }

  void error(String message,
      {String? tag, String? stackTrace, Map<String, dynamic>? metadata}) {
    _send('client:log', {
      'level': 'error',
      'message': message,
      if (tag != null) 'tag': tag,
      if (stackTrace != null) 'stackTrace': stackTrace,
      if (metadata != null) 'metadata': metadata,
    });
  }

  void reportNetworkStart({
    required String requestId,
    required String method,
    required String url,
    Map<String, dynamic>? headers,
    dynamic body,
  }) {
    _send('client:network:request_start', {
      'requestId': requestId,
      'method': method,
      'url': url,
      'startTime': DateTime.now().millisecondsSinceEpoch,
      if (headers != null) 'requestHeaders': headers,
      if (body != null) 'requestBody': body,
    });
  }

  void reportNetworkComplete({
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
    final now = DateTime.now().millisecondsSinceEpoch;
    _send('client:network:request_complete', {
      'requestId': requestId,
      'method': method,
      'url': url,
      'statusCode': statusCode,
      'startTime': startTime,
      'endTime': now,
      'duration': now - startTime,
      if (requestHeaders != null) 'requestHeaders': requestHeaders,
      if (responseHeaders != null) 'responseHeaders': responseHeaders,
      if (requestBody != null) 'requestBody': requestBody,
      if (responseBody != null) 'responseBody': responseBody,
      if (error != null) 'error': error,
    });
  }

  void reportStateChange({
    required String stateManager,
    required String action,
    Map<String, dynamic>? previousState,
    Map<String, dynamic>? nextState,
    List<Map<String, dynamic>>? diff,
  }) {
    _send('client:state:change', {
      'stateManager': stateManager,
      'action': action,
      if (previousState != null) 'previousState': previousState,
      if (nextState != null) 'nextState': nextState,
      if (diff != null) 'diff': diff,
    });
  }

  void reportStorageOperation({
    required String storageType,
    required String key,
    dynamic value,
    required String operation,
  }) {
    _send('client:storage:operation', {
      'storageType': storageType,
      'key': key,
      if (value != null) 'value': value,
      'operation': operation,
    });
  }

  // ---- State snapshot ----

  void sendStateSnapshot({
    required String stateManager,
    required Map<String, dynamic> state,
  }) {
    _send('client:state:snapshot', {
      'stateManager': stateManager,
      'state': state,
    });
  }

  // ---- Benchmark API ----

  void benchmarkStart(String title) {
    _benchmarks[title] = [DateTime.now().millisecondsSinceEpoch];
  }

  void benchmarkStep(String title) {
    _benchmarks[title]?.add(DateTime.now().millisecondsSinceEpoch);
  }

  void benchmarkStop(String title) {
    final times = _benchmarks.remove(title);
    if (times == null || times.isEmpty) return;

    final startTime = times.first;
    final endTime = DateTime.now().millisecondsSinceEpoch;
    final steps = <Map<String, dynamic>>[];
    for (int i = 1; i < times.length; i++) {
      steps.add({
        'title': 'step $i',
        'timestamp': times[i],
        'delta': times[i] - times[i - 1],
      });
    }

    _send('client:benchmark', {
      'title': title,
      'startTime': startTime,
      'endTime': endTime,
      'duration': endTime - startTime,
      'steps': steps,
    });
  }

  // ---- Performance Profiling ----

  /// A [metricType] the desktop doesn't know shows as `custom`, named by
  /// [label] (the type itself when there is none).
  void reportPerformanceMetric({
    required String metricType,
    required double value,
    String? label,
    Map<String, dynamic>? metadata,
  }) {
    _send('client:performance:metric', {
      'metricType': metricType,
      'value': value,
      'label': label ?? metricType,
      if (metadata != null) 'metadata': metadata,
    });
  }

  void reportMemoryLeak({
    required String leakType,
    required String objectName,
    required String detail,
    String severity = 'warning',
    String? stackTrace,
    int? retainedSizeBytes,
    Map<String, dynamic>? metadata,
  }) {
    _send('client:memory:leak', {
      'leakType': leakType,
      'objectName': objectName,
      'detail': detail,
      'severity': severity,
      if (stackTrace != null) 'stackTrace': stackTrace,
      if (retainedSizeBytes != null) 'retainedSizeBytes': retainedSizeBytes,
      if (metadata != null) 'metadata': metadata,
    });
  }

  // ---- Custom Display ----

  /// Send a custom display value to DevConnect desktop.
  ///
  /// ```dart
  /// DevConnect.instance.display(
  ///   'User Profile',
  ///   value: {'name': 'John', 'age': 30},
  ///   preview: 'John, 30',
  ///   image: 'base64-encoded-image-string',
  /// );
  /// ```
  void display(
    String name, {
    dynamic value,
    String? preview,
    String? image,
    Map<String, dynamic>? metadata,
  }) {
    _send('client:display', {
      'name': name,
      if (value != null) 'value': value,
      if (preview != null) 'preview': preview,
      if (image != null) 'image': image,
      if (metadata != null) 'metadata': metadata,
    });
  }

  // ---- Async Operations (Saga/Task tracking) ----

  /// Report an async operation (saga step, background task, etc.).
  ///
  /// ```dart
  /// DevConnect.instance.reportAsyncOperation(
  ///   operationType: 'saga_call',
  ///   description: 'Fetching user data',
  ///   status: 'start',
  ///   sagaName: 'userSaga',
  /// );
  ///
  /// // Later, when it completes:
  /// DevConnect.instance.reportAsyncOperation(
  ///   operationType: 'saga_call',
  ///   description: 'Fetching user data',
  ///   status: 'resolve',
  ///   sagaName: 'userSaga',
  ///   duration: 350,
  ///   result: {'userId': 123},
  /// );
  /// ```
  void reportAsyncOperation({
    required String operationType,
    required String description,
    required String status,
    int? duration,
    String? sagaName,
    String? error,
    dynamic result,
    Map<String, dynamic>? metadata,
  }) {
    _send('client:async:operation', {
      'operationType': operationType,
      'description': description,
      'status': status,
      if (duration != null) 'duration': duration,
      if (sagaName != null) 'sagaName': sagaName,
      if (error != null) 'error': error,
      if (result != null) 'result': result,
      if (metadata != null) 'metadata': metadata,
    });
  }

  // ---- Custom commands ----

  void registerCommand(
      String name, dynamic Function(Map<String, dynamic>?) handler) {
    _commandHandlers[name] = handler;
    // Before the session starts, it announces every command so far.
    if (_ready) _announceCommands();
  }

  // ---- Databases ----

  void registerDatabase(String name,
      Future<List<Map<String, Object?>>> Function(String sql) query) {
    _databases[name] = query;
  }

  /// SQLite tables with their columns and row counts; empty if unreadable.
  @visibleForTesting
  static Future<List<Map<String, dynamic>>> sqliteTables(
          Future<List<Map<String, Object?>>> Function(String sql) query) =>
      server_commands.sqliteTables(query);

  /// Closes the connection; no reconnect follows until [connect].
  Future<void> disconnect() async {
    _closedByUser = true;
    _reconnectTimer?.cancel();
    await _drop();
  }
}
