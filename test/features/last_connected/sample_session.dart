import 'package:devconnect_manage_tool/models/device_info.dart';
import 'package:devconnect_manage_tool/models/disconnected_session.dart';
import 'package:devconnect_manage_tool/models/display/display_entry.dart';
import 'package:devconnect_manage_tool/models/log/benchmark_entry.dart';
import 'package:devconnect_manage_tool/models/log/error_event.dart';
import 'package:devconnect_manage_tool/models/log/log_entry.dart';
import 'package:devconnect_manage_tool/models/network/network_entry.dart';
import 'package:devconnect_manage_tool/models/performance/performance_entry.dart';
import 'package:devconnect_manage_tool/models/round/mock_entry.dart';
import 'package:devconnect_manage_tool/models/round/protocol_entry.dart';
import 'package:devconnect_manage_tool/models/state/state_change.dart';
import 'package:devconnect_manage_tool/models/storage/storage_entry.dart';

/// A session with one event of every kind History keeps.
DisconnectedSession sampleSession({DateTime? savedAt}) {
  const d = 'pixel';
  const t = 1763600000000;
  return DisconnectedSession(
    origin: SessionOrigin.reload,
    savedAt: savedAt ?? DateTime(2026, 11, 27, 10, 15),
    deviceInfo: const DeviceInfo(
      deviceId: d,
      deviceName: 'Pixel 9',
      platform: 'react_native',
      osVersion: 'Android 16',
      appName: 'Demo App',
      appVersion: '1.0.0',
      trust: 'pairing',
      capabilities: ['heartbeat', 'pairing'],
    ),
    logs: const [
      LogEntry(
        id: 'l1',
        deviceId: d,
        level: LogLevel.warn,
        message: 'slow login',
        timestamp: t,
        metadata: {'ms': 900},
        tag: 'auth',
      ),
    ],
    networkEntries: const [
      NetworkEntry(
        id: 'n1',
        deviceId: d,
        method: 'POST',
        url: 'https://api.example.com/login',
        statusCode: 201,
        requestHeaders: {'content-type': 'application/json'},
        requestBody: {'user': 'ann'},
        responseBody: '{"ok":true}',
        startTime: t,
        endTime: t + 5,
        duration: 5,
        isComplete: true,
      ),
    ],
    stateChanges: const [
      StateChange(
        id: 's1',
        deviceId: d,
        stateManagerType: 'redux',
        actionName: 'auth/login',
        nextState: {'user': 'ann'},
        diff: [StateDiffEntry(path: 'user', operation: 'add', newValue: 'ann')],
        timestamp: t,
      ),
    ],
    storageEntries: const [
      StorageEntry(
        id: 'k1',
        deviceId: d,
        storageType: StorageType.secureStorage,
        key: 'token',
        value: '***',
        operation: 'write',
        timestamp: t,
      ),
    ],
    errors: const [
      ErrorEvent(
        id: 'e1',
        deviceId: d,
        platform: ErrorPlatform.js,
        severity: ErrorSeverity.error,
        message: 'boom',
        timestamp: t,
        stackTrace: 'at login (main.js:1:2)',
        mapId: 'main',
      ),
    ],
    display: const [
      DisplayEntry(
        id: 'd1',
        deviceId: d,
        name: 'cart',
        timestamp: t,
        value: {'items': 2},
      ),
    ],
    asyncOps: const [
      AsyncOperationEntry(
        id: 'a1',
        deviceId: d,
        operationType: AsyncOperationType.sagaCall,
        description: 'fetchUser',
        status: AsyncOperationStatus.resolve,
        timestamp: t,
        duration: 3,
      ),
    ],
    benchmarks: const [
      BenchmarkEntry(
        id: 'b1',
        deviceId: d,
        title: 'startup',
        startTime: t,
        endTime: t + 9,
        duration: 9,
        steps: [BenchmarkStep(title: 'init', timestamp: t + 4, delta: 4)],
      ),
    ],
    performance: const [
      PerformanceEntry(
        id: 'p1',
        deviceId: d,
        metricType: PerformanceMetricType.custom,
        value: 12.5,
        timestamp: t,
        label: 'Native heap (MB)',
      ),
    ],
    leaks: const [
      MemoryLeakEntry(
        id: 'm1',
        deviceId: d,
        leakType: MemoryLeakType.undisposedTimer,
        objectName: 'Timer',
        detail: 'never cancelled',
        severity: MemoryLeakSeverity.warning,
        timestamp: t,
      ),
    ],
    graphql: const [
      GraphqlEntry(
        id: 'g1',
        deviceId: d,
        operation: 'Me',
        type: 'query',
        variables: {'id': 1},
        isComplete: true,
        timestamp: t,
        latencyMs: 7,
        data: {'me': 'ann'},
      ),
    ],
    websocket: const [
      WebsocketFrameEntry(
        id: 'w1',
        deviceId: d,
        url: 'wss://chat.example.com',
        connectionId: 'c1',
        direction: 'sent',
        payload: 'ping',
        sizeBytes: 4,
        timestamp: t,
      ),
    ],
    grpc: const [
      GrpcCallEntry(
        id: 'r1',
        deviceId: d,
        service: 'Greeter',
        method: 'SayHello',
        request: '{}',
        timestamp: t,
        status: 'ok',
      ),
    ],
    mockAudit: const [
      MockedRequestEntry(
        id: 'x1',
        deviceId: d,
        method: 'GET',
        url: 'https://api.example.com/flags',
        matchedRuleId: 'rule-1',
        matchedRuleName: 'Flags off',
        statusCode: 404,
        timestamp: t,
      ),
    ],
  );
}
