import 'package:uuid/uuid.dart';

import 'device_info.dart';
import 'display/display_entry.dart';
import 'log/benchmark_entry.dart';
import 'log/error_event.dart';
import 'log/log_entry.dart';
import 'network/network_entry.dart';
import 'performance/performance_entry.dart';
import 'round/mock_entry.dart';
import 'round/protocol_entry.dart';
import 'state/state_change.dart';
import 'storage/storage_entry.dart';

/// How a session got into History.
enum SessionOrigin {
  /// The device left and stayed away.
  disconnect,

  /// The app reloaded while "Clear data when an app reloads" was on.
  reload,

  /// Opened from a `.devconnect.json` file.
  imported,
}

/// `format` of a `.devconnect.json` session file.
const sessionFileFormat = 'devconnect-session';

/// The session file `version` this desktop writes and reads.
const sessionFileVersion = 1;

const _uuid = Uuid();

/// One device's events, as History keeps them.
class DisconnectedSession {
  /// Stable for the session's life, across restarts too.
  final String id;
  final SessionOrigin origin;
  final DeviceInfo deviceInfo;

  /// When the session entered History (for a live export: now).
  final DateTime savedAt;
  final List<LogEntry> logs;
  final List<NetworkEntry> networkEntries;
  final List<StateChange> stateChanges;
  final List<StorageEntry> storageEntries;
  final List<ErrorEvent> errors;
  final List<DisplayEntry> display;
  final List<AsyncOperationEntry> asyncOps;
  final List<BenchmarkEntry> benchmarks;
  final List<PerformanceEntry> performance;
  final List<MemoryLeakEntry> leaks;
  final List<GraphqlEntry> graphql;
  final List<WebsocketFrameEntry> websocket;
  final List<GrpcCallEntry> grpc;
  final List<MockedRequestEntry> mockAudit;

  DisconnectedSession({
    String? id,
    this.origin = SessionOrigin.disconnect,
    required this.deviceInfo,
    required this.savedAt,
    this.logs = const [],
    this.networkEntries = const [],
    this.stateChanges = const [],
    this.storageEntries = const [],
    this.errors = const [],
    this.display = const [],
    this.asyncOps = const [],
    this.benchmarks = const [],
    this.performance = const [],
    this.leaks = const [],
    this.graphql = const [],
    this.websocket = const [],
    this.grpc = const [],
    this.mockAudit = const [],
  }) : id = id ?? _uuid.v4();

  int get totalEvents =>
      logs.length +
      networkEntries.length +
      stateChanges.length +
      storageEntries.length +
      errors.length +
      display.length +
      asyncOps.length +
      benchmarks.length +
      performance.length +
      leaks.length +
      graphql.length +
      websocket.length +
      grpc.length +
      mockAudit.length;

  /// Every event, whatever its kind.
  List<Object> get events => [
    ...logs,
    ...networkEntries,
    ...stateChanges,
    ...storageEntries,
    ...errors,
    ...display,
    ...asyncOps,
    ...benchmarks,
    ...performance,
    ...leaks,
    ...graphql,
    ...websocket,
    ...grpc,
    ...mockAudit,
  ];

  /// The `.devconnect.json` file. Entries are model objects that
  /// `jsonEncode` turns into their `toJson()`.
  Map<String, dynamic> toJson({String desktopVersion = ''}) => {
    'format': sessionFileFormat,
    'version': sessionFileVersion,
    'exportedAt': DateTime.now().toIso8601String(),
    'desktopVersion': desktopVersion,
    'device': deviceInfo.toJson(),
    'events': {
      'logs': logs,
      'network': networkEntries,
      'state': stateChanges,
      'storage': storageEntries,
      'errors': errors,
      'display': display,
      'async': asyncOps,
      'benchmarks': benchmarks,
      'performance': performance,
      'leaks': leaks,
      'graphql': graphql,
      'websocket': websocket,
      'grpc': grpc,
      'mockAudit': mockAudit,
    },
  };

  /// [toJson] plus what History needs to bring the session back as it was.
  Map<String, dynamic> toHistoryJson() => {
    ...toJson(),
    'id': id,
    'origin': origin.name,
    'savedAt': savedAt.toIso8601String(),
  };

  /// Reads [json] as [toHistoryJson] wrote it or, when [imported], as a
  /// session file from anywhere: a new id, saved now. Throws a
  /// [FormatException] saying what's wrong when it isn't one.
  factory DisconnectedSession.fromJson(Object? json, {bool imported = false}) {
    if (json is! Map<String, dynamic> || json['format'] != sessionFileFormat) {
      throw const FormatException('Not a DevConnect session file');
    }
    if (json['version'] != sessionFileVersion) {
      throw FormatException(
        'Session file version ${json['version']} is not supported',
      );
    }
    final device = json['device'];
    final events = json['events'];
    if (device is! Map<String, dynamic> || events is! Map<String, dynamic>) {
      throw const FormatException('The file has no device or no events');
    }
    List<T> list<T>(String key, T Function(Map<String, dynamic>) read) => [
      for (final e in events[key] as List? ?? const [])
        read(e as Map<String, dynamic>),
    ];
    try {
      return DisconnectedSession(
        id: imported ? null : json['id'] as String,
        origin: imported
            ? SessionOrigin.imported
            : SessionOrigin.values.byName(json['origin'] as String),
        savedAt: imported
            ? DateTime.now()
            : DateTime.parse(json['savedAt'] as String),
        deviceInfo: DeviceInfo.fromJson(device),
        logs: list('logs', LogEntry.fromJson),
        networkEntries: list('network', NetworkEntry.fromJson),
        stateChanges: list('state', StateChange.fromJson),
        storageEntries: list('storage', StorageEntry.fromJson),
        errors: list('errors', ErrorEvent.fromJson),
        display: list('display', DisplayEntry.fromJson),
        asyncOps: list('async', AsyncOperationEntry.fromJson),
        benchmarks: list('benchmarks', BenchmarkEntry.fromJson),
        performance: list('performance', PerformanceEntry.fromJson),
        leaks: list('leaks', MemoryLeakEntry.fromJson),
        graphql: list('graphql', GraphqlEntry.fromJson),
        websocket: list('websocket', WebsocketFrameEntry.fromJson),
        grpc: list('grpc', GrpcCallEntry.fromJson),
        mockAudit: list('mockAudit', MockedRequestEntry.fromJson),
      );
    } catch (e) {
      // A field of the wrong type, a missing one or an unknown enum value.
      throw FormatException('Unreadable session file ($e)');
    }
  }
}
