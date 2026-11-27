import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;

import '../core/constants/ws_constants.dart';
import '../core/utils/network/network_service_detector.dart';
import '../core/utils/network/network_url_utils.dart';
import '../models/device_info.dart';
import '../models/log/log_entry.dart';
import '../models/log/error_event.dart';
import '../models/network/network_entry.dart';
import '../models/state/state_change.dart';
import '../models/display/display_entry.dart';
import '../models/performance/performance_entry.dart';
import '../models/storage/storage_entry.dart';
import '../models/round/state_round_entry.dart';
import '../models/round/protocol_entry.dart';
import '../models/round/mock_entry.dart';
import 'command_tracker.dart';
import 'protocol/dc_message.dart';
import 'ws_server.dart';
import 'package:uuid/uuid.dart';

export 'command_tracker.dart'
    show CommandRejection, CommandResult, CommandStatus;

part 'handlers/display_messages.dart';
part 'handlers/log_messages.dart';
part 'handlers/network_messages.dart';
part 'handlers/payload_fields.dart';
part 'handlers/performance_messages.dart';
part 'handlers/round_messages.dart';
part 'handlers/state_messages.dart';
part 'handlers/storage_messages.dart';

class WsMessageHandler {
  final WsServer server;

  final _logController = StreamController<LogEntry>.broadcast();
  final _networkController = StreamController<NetworkEntry>.broadcast();
  final _stateController = StreamController<StateChange>.broadcast();
  final _storageController = StreamController<StorageEntry>.broadcast();
  final _deviceController = StreamController<DeviceInfo>.broadcast();
  final _disconnectController = StreamController<String>.broadcast();
  final _benchmarkController = StreamController<Map<String, dynamic>>.broadcast();
  final _stateSnapshotController = StreamController<Map<String, dynamic>>.broadcast();
  final _customResultController = StreamController<Map<String, dynamic>>.broadcast();
  final _customCommandsController = StreamController<Map<String, dynamic>>.broadcast();
  final _databaseSchemaController = StreamController<Map<String, dynamic>>.broadcast();
  final _storageSnapshotController = StreamController<Map<String, dynamic>>.broadcast();
  final _layoutController = StreamController<Map<String, dynamic>>.broadcast();
  final _databaseQueryController = StreamController<Map<String, dynamic>>.broadcast();
  final _performanceController = StreamController<PerformanceEntry>.broadcast();
  final _memoryLeakController = StreamController<MemoryLeakEntry>.broadcast();
  final _displayController = StreamController<DisplayEntry>.broadcast();
  final _asyncOpController = StreamController<AsyncOperationEntry>.broadcast();
  final _errorController = StreamController<ErrorEvent>.broadcast();

  // Round 2-5 streams.
  final _stateRoundController = StreamController<StateRoundEntry>.broadcast();
  final _graphqlController = StreamController<GraphqlEntry>.broadcast();
  final _websocketController = StreamController<WebsocketFrameEntry>.broadcast();
  final _grpcController = StreamController<GrpcCallEntry>.broadcast();
  final _mockAuditController = StreamController<MockedRequestEntry>.broadcast();
  final _breakpointHitController =
      StreamController<Map<String, dynamic>>.broadcast();
  final _breakpointTimeoutController =
      StreamController<Map<String, dynamic>>.broadcast();
  final _commandRejectedController =
      StreamController<CommandRejection>.broadcast();
  final _commands = CommandTracker();

  /// `client:breakpoint:hit` payloads (`hitId`, `ruleId`, `stage`,
  /// `requestId`, `request`, `response?`) plus `deviceId`.
  Stream<Map<String, dynamic>> get onBreakpointHit =>
      _breakpointHitController.stream;

  /// `{hitId, deviceId}`: the app stopped holding that request.
  Stream<Map<String, dynamic>> get onBreakpointTimeout =>
      _breakpointTimeoutController.stream;

  /// Every `client:command_rejected`, tracked or not, for global toasts.
  Stream<CommandRejection> get onCommandRejected =>
      _commandRejectedController.stream;

  Stream<LogEntry> get onLog => _logController.stream;
  Stream<NetworkEntry> get onNetwork => _networkController.stream;
  Stream<StateChange> get onState => _stateController.stream;
  Stream<StorageEntry> get onStorage => _storageController.stream;
  Stream<DeviceInfo> get onDeviceConnected => _deviceController.stream;
  Stream<String> get onDeviceDisconnected => _disconnectController.stream;

  /// `client:benchmark` payloads plus `deviceId`; `steps` holds the
  /// `client:benchmark:step`s sent ahead when the payload lists none.
  Stream<Map<String, dynamic>> get onBenchmark => _benchmarkController.stream;
  Stream<Map<String, dynamic>> get onStateSnapshot => _stateSnapshotController.stream;
  Stream<Map<String, dynamic>> get onCustomResult => _customResultController.stream;

  /// `{deviceId, commands}`: the custom commands a device's app registered.
  Stream<Map<String, dynamic>> get onCustomCommands =>
      _customCommandsController.stream;

  /// `{deviceId, width, height, screenshot, root}`: the app's screen and
  /// view tree.
  Stream<Map<String, dynamic>> get onLayoutSnapshot => _layoutController.stream;

  /// `{deviceId, storageType, entries, error?}`: a store's current contents.
  Stream<Map<String, dynamic>> get onStorageSnapshot =>
      _storageSnapshotController.stream;

  /// `{deviceId, databases}`: the app's registered databases and tables.
  Stream<Map<String, dynamic>> get onDatabaseSchema =>
      _databaseSchemaController.stream;

  /// `{deviceId, database, columns, rows, truncated, error, executionTimeMs}`.
  Stream<Map<String, dynamic>> get onDatabaseQueryResult =>
      _databaseQueryController.stream;
  Stream<PerformanceEntry> get onPerformance => _performanceController.stream;
  Stream<MemoryLeakEntry> get onMemoryLeak => _memoryLeakController.stream;
  Stream<DisplayEntry> get onDisplay => _displayController.stream;
  Stream<AsyncOperationEntry> get onAsyncOperation => _asyncOpController.stream;
  Stream<ErrorEvent> get onError => _errorController.stream;
  Stream<StateRoundEntry> get onStateRound => _stateRoundController.stream;
  Stream<GraphqlEntry> get onGraphql => _graphqlController.stream;
  Stream<WebsocketFrameEntry> get onWebsocket => _websocketController.stream;
  Stream<GrpcCallEntry> get onGrpc => _grpcController.stream;
  Stream<MockedRequestEntry> get onMockAudit => _mockAuditController.stream;

  late final StreamSubscription<DCMessage> _messageSub;
  late final StreamSubscription<DeviceInfo> _connectionSub;
  late final StreamSubscription<String> _disconnectionSub;

  /// State for an open round-trip (start seen, complete still pending).
  /// All messages — start, complete, success, error — of a single
  /// logical request share the same canonical id.
  ///
  /// Key = canonical id (which we mint once per round-trip).
  /// Value = the bare `requestId` so we can look up "is this requestId
  /// currently busy with another open round-trip?" when a new message
  /// arrives.
  final _openTrips = <String, String>{}; // canonicalId -> base requestId
  int _networkSeq = 0;
  final _uuid = const Uuid();

  /// Tracks ids we've already emitted for one-shot entries (log, state,
  /// storage, performance, display, async, error). If a client reuses
  /// the same `message.id` across two messages — e.g. a retried log or
  /// a state snapshot sent twice — we disambiguate so the row in the
  /// UI list stays a distinct entry.
  final _seenMessageIds = <String>{};
  int _genericSeq = 0;

  /// Round-trip bookkeeping for WebSocket connections. Keyed by
  /// `connectionId` so we can pair `ws_open` with the matching
  /// `ws_close` (close code/reason are surfaced on the close entry).
  /// Trimmed to a hard cap to avoid unbounded growth from long-lived
  /// sockets.
  final _openWebsocketConnections = <String, String>{}; // connectionId -> url
  int _wsConnectionSeq = 0;

  /// Round-trip bookkeeping for gRPC calls (Android splits one call
  /// into `_start` + `_end`). Keyed by `callId`, same dedup pattern as
  /// `_openTrips` for network requests.
  final _openGrpcCalls = <String, String>{}; // canonicalId -> callId
  int _grpcSeq = 0;

  /// Requests still waiting for their other half, oldest first, keyed by
  /// device + operation (GraphQL) or device + service/method (gRPC): how
  /// a response finds its request when an older SDK sends no
  /// `operationId` / `callId`.
  final _pendingGraphql = <String, List<String>>{};
  final _pendingGrpc = <String, List<String>>{};

  /// `client:benchmark:step`s waiting for the `client:benchmark` that ends
  /// their run, by `deviceId/benchmarkId`.
  final _pendingBenchmarkSteps = <String, List<Map<String, dynamic>>>{};

  /// Uploaded source maps by `mapId`, oldest first: the map as sent, the
  /// devices that sent it and the bundle/build it is for. Used by the
  /// Error stack panel to symbolicate minified frames.
  final _sourceMaps =
      <
        String,
        ({
          Set<String> devices,
          String? bundleName,
          String? buildId,
          Object map,
        })
      >{};

  /// Mint a unique id for a one-shot entry (log, state, storage, etc.).
  /// Unlike network round-trips these don't have a `start`/`complete`
  /// pair, so we just guarantee that no two entries ever share the
  /// same id — if `message.id` was already seen, disambiguate.
  String _uniqueOneShotId(String messageId) {
    if (_seenMessageIds.add(messageId)) {
      _trimSeenMessageIds();
      return messageId;
    }
    final seq = (++_genericSeq).toRadixString(36);
    final micros = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    final rand = _uuid.v4().substring(0, 4);
    final newId = '$messageId-$micros-$seq-$rand';
    _seenMessageIds.add(newId);
    _trimSeenMessageIds();
    return newId;
  }

  void _trimSeenMessageIds() {
    if (_seenMessageIds.length <= 4096) return;
    final drop = _seenMessageIds.length - 2048;
    final keys = _seenMessageIds.toList(growable: false);
    for (var i = 0; i < drop; i++) {
      _seenMessageIds.remove(keys[i]);
    }
  }

  WsMessageHandler({required this.server}) {
    _messageSub = server.onMessage.listen(_handleGuarded);
    _connectionSub = server.onConnection.listen((device) => _deviceController.add(device));
    _disconnectionSub = server.onDisconnection.listen((id) => _disconnectController.add(id));
  }

  /// [_handleMessage], with a message it can't read dropped and noted
  /// rather than thrown into the zone.
  void _handleGuarded(DCMessage message) {
    try {
      _handleMessage(message);
    } catch (e) {
      debugPrint(
        'DevConnect: dropped ${message.type} from ${message.deviceId} ($e)',
      );
    }
  }

  void _handleMessage(DCMessage message) {
    if (message.correlationId != null) _settleCommand(message);
    switch (message.type) {
      case WsMessageTypes.clientLog:
        _handleLog(message);
        break;
      case WsMessageTypes.clientNetworkRequestStart:
      case WsMessageTypes.clientNetworkRequestComplete:
        _handleNetwork(message);
        break;
      case WsMessageTypes.clientStateChange:
        _handleState(message);
        break;
      case WsMessageTypes.clientStorageOperation:
        _handleStorage(message);
        break;
      case WsMessageTypes.clientLayoutSnapshot:
        _layoutController.add({
          'deviceId': message.deviceId,
          'correlationId': ?message.correlationId,
          ...message.payload,
        });
        break;
      case WsMessageTypes.clientStorageAllData:
        _storageSnapshotController.add({
          'deviceId': message.deviceId,
          'correlationId': ?message.correlationId,
          ...message.payload,
        });
        break;
      case WsMessageTypes.clientBenchmark:
        _handleBenchmark(message);
        break;
      case WsMessageTypes.clientStateSnapshot:
        _stateSnapshotController.add({
          'deviceId': message.deviceId,
          ...message.payload,
        });
        _handleStateSnapshot(message);
        break;
      case WsMessageTypes.clientPerformanceMetric:
        _handlePerformance(message);
        break;
      case WsMessageTypes.clientMemoryLeak:
        _handleMemoryLeak(message);
        break;
      case WsMessageTypes.clientDisplay:
        _handleDisplay(message);
        break;
      case WsMessageTypes.clientAsyncOperation:
        _handleAsyncOperation(message);
        break;
      case WsMessageTypes.clientError:
      case WsMessageTypes.clientCrash:
        _handleError(message);
        break;
      case WsMessageTypes.clientCustom:
      case WsMessageTypes.clientCustomCommandResult:
        _customResultController.add({
          'deviceId': message.deviceId,
          'correlationId': message.correlationId,
          ...message.payload,
        });
        break;
      case WsMessageTypes.clientCustomCommands:
        _customCommandsController.add({
          'deviceId': message.deviceId,
          'commands': [
            for (final c in message.payload['commands'] as List? ?? const [])
              if (c is String) c,
          ],
        });
        break;
      case WsMessageTypes.clientDatabaseSchema:
        _databaseSchemaController.add({
          'deviceId': message.deviceId,
          'correlationId': ?message.correlationId,
          ...message.payload,
        });
        break;
      case WsMessageTypes.clientDatabaseQueryResult:
        _databaseQueryController.add({
          'deviceId': message.deviceId,
          'correlationId': ?message.correlationId,
          ...message.payload,
        });
        break;
      case WsMessageTypes.clientBlocChange:
      case WsMessageTypes.clientProviderUpdate:
      case WsMessageTypes.clientReactQueryChange:
      case WsMessageTypes.clientApolloOperation:
        _handleStateRound(message);
        break;
      case WsMessageTypes.clientGraphqlOperation:
      case WsMessageTypes.clientGraphqlResponse:
        _handleGraphql(message);
        break;
      case WsMessageTypes.clientWebsocketOpen:
      case WsMessageTypes.clientWebsocketFrame:
      case WsMessageTypes.clientWebsocketClose:
        _handleWebsocket(message);
        break;
      case WsMessageTypes.clientGrpcCallStart:
      case WsMessageTypes.clientGrpcCallEnd:
      case WsMessageTypes.clientGrpcCall:
        _handleGrpc(message);
        break;
      case WsMessageTypes.clientBenchmarkStep:
        _handleBenchmarkStep(message);
        break;
      case WsMessageTypes.clientMockedRequest:
        _handleMockAudit(message);
        break;
      case WsMessageTypes.clientSourceMapUpload:
        _handleSourceMap(message);
        break;
      case WsMessageTypes.clientCommandRejected:
        _commandRejectedController.add(CommandRejection(
          deviceId: message.deviceId,
          command: '${message.payload['command'] ?? ''}',
          reason: _rejectionReason(message),
        ));
        break;
      case WsMessageTypes.clientBreakpointHit:
        if (message.payload['hitId'] is String) {
          _breakpointHitController.add(
            {...message.payload, 'deviceId': message.deviceId},
          );
        }
        break;
      case WsMessageTypes.clientBreakpointTimeout:
        if (message.payload['hitId'] is String) {
          _breakpointTimeoutController.add(
            {...message.payload, 'deviceId': message.deviceId},
          );
        }
        break;
    }
  }

  String _rejectionReason(DCMessage message) =>
      '${message.payload['reason'] ?? 'unknown'}';

  /// A reply settles the command it answers: an ack, a rejection, or any
  /// other message carrying the command's id is its result.
  void _settleCommand(DCMessage message) => _commands.complete(
    message.correlationId,
    message.deviceId,
    switch (message.type) {
      WsMessageTypes.clientCommandAck => const CommandResult(
        CommandStatus.acked,
      ),
      WsMessageTypes.clientCommandRejected => CommandResult(
        CommandStatus.rejected,
        reason: _rejectionReason(message),
      ),
      _ => CommandResult(CommandStatus.result, payload: message.payload),
    },
  );

  // ---- Server -> Client commands ----

  /// Sends command [type] to [deviceId] with `correlationId` = its `id`;
  /// completes with the app's ack, rejection or result message, or as
  /// timed out after [timeout] (old SDKs never answer).
  Future<CommandResult> sendCommand(
    String deviceId,
    String type,
    Map<String, dynamic> payload, {
    Duration timeout = const Duration(seconds: 5),
  }) {
    final id = _uuid.v4();
    final result = _commands.track(id, deviceId, timeout);
    server.sendToDevice(deviceId, DCMessage(
      id: id,
      type: type,
      deviceId: 'server',
      timestamp: DateTime.now().millisecondsSinceEpoch,
      payload: payload,
      correlationId: id,
    ));
    return result;
  }

  /// Dispatch a Redux action to the app
  Future<CommandResult> dispatchReduxAction(
          String deviceId, Map<String, dynamic> action) =>
      sendCommand(
          deviceId, WsMessageTypes.serverReduxDispatch, {'action': action});

  /// Restore state snapshot on the app
  Future<CommandResult> restoreState(
          String deviceId, Map<String, dynamic> state) =>
      sendCommand(deviceId, WsMessageTypes.serverStateRestore, {'state': state});

  /// Sends a custom command to the app. Returns the id the SDKs echo back
  /// as `correlationId` in `client:custom:command_result`.
  String sendCustomCommand(String deviceId, String command, {Map<String, dynamic>? args}) {
    final id = _uuid.v4();
    server.sendToDevice(deviceId, DCMessage(
      id: id,
      type: WsMessageTypes.serverCustomCommand,
      deviceId: 'server',
      timestamp: DateTime.now().millisecondsSinceEpoch,
      payload: {'command': command, if (args != null) 'args': args},
      correlationId: id,
    ));
    return id;
  }

  /// Asks the app for the contents of its registered stores (or just
  /// [storageType]); each comes back as `client:storage:all_data`.
  Future<CommandResult> requestStorage(String deviceId, {String? storageType}) => sendCommand(
      deviceId, WsMessageTypes.serverStorageRequestAll,
      {'storageType': ?storageType});

  Future<CommandResult> writeStorage(String deviceId, String storageType, String key, Object? value) =>
      sendCommand(deviceId, WsMessageTypes.serverStorageWrite,
          {'storageType': storageType, 'key': key, 'value': value});

  Future<CommandResult> deleteStorage(String deviceId, String storageType, String key) => sendCommand(
      deviceId, WsMessageTypes.serverStorageDelete,
      {'storageType': storageType, 'key': key});

  Future<CommandResult> clearStorage(String deviceId, String storageType) => sendCommand(
      deviceId, WsMessageTypes.serverStorageClear, {'storageType': storageType});

  /// Asks the app for its screen and view tree (`client:layout:snapshot`).
  Future<CommandResult> captureLayout(String deviceId) =>
      sendCommand(deviceId, WsMessageTypes.serverLayoutCapture, const {});

  /// Opens [url] in the app, as a deep link.
  Future<CommandResult> openUrl(String deviceId, String url) =>
      sendCommand(deviceId, WsMessageTypes.serverOpenUrl, {'url': url});

  /// Opens the React Native dev menu.
  Future<CommandResult> showDevMenu(String deviceId) =>
      sendCommand(deviceId, WsMessageTypes.serverDevMenu, const {});

  /// Applies network conditions to the app's own HTTP traffic.
  Future<CommandResult> setNetworkConditions(String deviceId, {int latencyMs = 0, bool offline = false}) =>
      sendCommand(deviceId, WsMessageTypes.serverNetworkThrottle,
          {'latencyMs': latencyMs, 'offline': offline});

  /// Has the app send [entry]'s request again, `edited` with whichever of
  /// [method], [url], [headers] and [body] is given.
  Future<CommandResult> replayRequest(
    NetworkEntry entry, {
    String? method,
    String? url,
    Map<String, dynamic>? headers,
    Object? body,
  }) => sendCommand(
      entry.deviceId, WsMessageTypes.serverNetworkReplay, {
        'requestId': entry.id,
        'method': method ?? entry.method,
        'url': url ?? entry.url,
        'headers': headers ?? entry.requestHeaders,
        'body': ?(body ?? entry.requestBody),
        'edited':
            method != null || url != null || headers != null || body != null,
      });

  /// Asks the app for the tables of every database it registered; they
  /// come back as `client:database:schema`.
  Future<CommandResult> requestDatabaseSchema(String deviceId) => sendCommand(
      deviceId, WsMessageTypes.serverDatabaseRequestSchema, const {});

  /// Runs [sql] on the app's [database]; the rows come back as
  /// `client:database:query_result`, the result this completes with when
  /// the app echoes the query's id.
  Future<CommandResult> queryDatabase(
    String deviceId,
    String database,
    String sql, {
    Duration timeout = const Duration(seconds: 5),
  }) => sendCommand(
    deviceId,
    WsMessageTypes.serverDatabaseQuery,
    {'database': database, 'sql': sql},
    timeout: timeout,
  );

  /// Ask the connected device app to reload itself.
  /// On Flutter: triggers full widget rebuild (`reassembleApplication`).
  /// On React Native: triggers Metro reload (`DevSettings.reload()`).
  /// On Android: recreates the host activity.
  Future<CommandResult> triggerReload(String deviceId) =>
      sendCommand(deviceId, WsMessageTypes.serverReload, const {});

  /// "Hot restart" — a heavier variant of [triggerReload].
  /// Primarily a Flutter-only concept: the official hot-restart tears down
  /// every `State` (the same way killing and re-launching the app does)
  /// without losing the Dart isolate. We surface it on the wire so the UI
  /// can offer the same Hot Reload / Hot Restart pair that the Flutter IDE
  /// does. Non-Flutter SDKs fall back to the same behaviour as
  /// [triggerReload] (RN reloads Metro, Android recreates the activity).
  Future<CommandResult> triggerHotRestart(String deviceId) =>
      sendCommand(deviceId, WsMessageTypes.serverHotRestart, const {});

  /// Round 4: replace the SDK's mock-rule list with [rules].
  Future<CommandResult> installMockRules(String deviceId, List<MockRule> rules) =>
      sendCommand(deviceId, WsMessageTypes.serverMockRulesInstall, {
        'rules': rules.map((r) => r.toWireJson()).toList(),
      });

  /// Round 4: clear every mock rule on the SDK side — an empty rule list,
  /// which every SDK applies (none handles a separate clear message).
  Future<CommandResult> clearMockRules(String deviceId) =>
      installMockRules(deviceId, const []);

  /// Replaces the app's breakpoint rules (`{id, enabled, method,
  /// urlPattern, stage}` each).
  Future<CommandResult> updateBreakpoints(
    String deviceId,
    List<Map<String, dynamic>> rules,
  ) => sendCommand(
    deviceId,
    WsMessageTypes.serverBreakpointsUpdate,
    {'rules': rules},
  );

  /// Releases the request held by breakpoint hit [hitId]: [action] is
  /// `continue` (with any edited [request] / [response]) or `abort`.
  Future<CommandResult> resumeBreakpoint(
    String deviceId,
    String hitId, {
    required String action,
    Map<String, dynamic>? request,
    Map<String, dynamic>? response,
  }) => sendCommand(deviceId, WsMessageTypes.serverBreakpointResume, {
    'hitId': hitId,
    'action': action,
    'request': ?request,
    'response': ?response,
  });

  /// The uploaded source maps that may symbolicate [error], best first:
  /// the one it names, else its device's for its bundle and build, newest
  /// first. Each `map` is as the app sent it (see `symbolicate`).
  List<({String id, Object map})> sourceMapsFor(ErrorEvent error) =>
      _sourceMapsFor(error);

  void dispose() {
    _messageSub.cancel();
    _connectionSub.cancel();
    _disconnectionSub.cancel();
    _logController.close();
    _networkController.close();
    _stateController.close();
    _storageController.close();
    _deviceController.close();
    _disconnectController.close();
    _benchmarkController.close();
    _stateSnapshotController.close();
    _customResultController.close();
    _customCommandsController.close();
    _databaseSchemaController.close();
    _storageSnapshotController.close();
    _layoutController.close();
    _databaseQueryController.close();
    _performanceController.close();
    _memoryLeakController.close();
    _displayController.close();
    _asyncOpController.close();
    _errorController.close();
    _stateRoundController.close();
    _graphqlController.close();
    _websocketController.close();
    _grpcController.close();
    _mockAuditController.close();
    _breakpointHitController.close();
    _breakpointTimeoutController.close();
    _commandRejectedController.close();
    _commands.dispose();
  }
}
