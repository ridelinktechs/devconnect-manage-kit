import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:devconnect_manage_tool/core/constants/ws_constants.dart';
import 'package:devconnect_manage_tool/features/performance/provider/performance_providers.dart';
import 'package:devconnect_manage_tool/models/performance/performance_entry.dart';
import 'package:devconnect_manage_tool/server/providers/server_providers.dart';
import 'package:devconnect_manage_tool/server/ws_message_handler.dart';

import '../helpers/fake_ws_server.dart';

void main() {
  late FakeWsServer server;
  late WsMessageHandler handler;

  setUp(() {
    server = FakeWsServer();
    handler = WsMessageHandler(server: server);
  });
  tearDown(() => handler.dispose());

  /// The first event [stream] emits once [payload] arrives as [type].
  Future<T> receive<T>(
    Stream<T> stream,
    String type,
    Map<String, dynamic> payload,
  ) {
    final first = stream.first.timeout(const Duration(seconds: 2));
    server.emit(deviceMessage(type, payload));
    return first;
  }

  test('a log keeps metadata that is not an object, and odd fields', () async {
    final array = await receive(handler.onLog, WsMessageTypes.clientLog, {
      'level': 'warn',
      'message': 42,
      'metadata': [1, 2],
    });
    expect(array.message, '42');
    expect(array.metadata, {
      'value': [1, 2],
    });

    final date = await receive(handler.onLog, WsMessageTypes.clientLog, {
      'level': 7,
      'message': 'at',
      'metadata': '2026-11-26T10:00:00.000Z',
      'tag': {'name': 'auth'},
    });
    expect(date.metadata, {'value': '2026-11-26T10:00:00.000Z'});
    expect(date.tag, '{"name":"auth"}');
  });

  test('display, async, state, perf and leak payloads with odd types still '
      'arrive', () async {
    final display = await receive(
      handler.onDisplay,
      WsMessageTypes.clientDisplay,
      {'name': 3, 'metadata': 'note', 'image': 12},
    );
    expect(display.name, '3');
    expect(display.metadata, {'value': 'note'});
    expect(display.image, isNull);

    final op = await receive(
      handler.onAsyncOperation,
      WsMessageTypes.clientAsyncOperation,
      {
        'description': 'load',
        'duration': 12.7,
        'error': {'name': 'Error', 'message': 'boom'},
      },
    );
    expect(op.duration, 12);
    expect(op.error, '{"name":"Error","message":"boom"}');

    final state = await receive(
      handler.onState,
      WsMessageTypes.clientStateChange,
      {
        'action': 'todos/add',
        'nextState': [1],
        'diff': [
          'garbage',
          {'path': 'todos.0', 'operation': 'add', 'newValue': 1},
        ],
      },
    );
    expect(state.nextState, {
      'value': [1],
    });
    expect(state.diff.single.path, 'todos.0');

    final metric = await receive(
      handler.onPerformance,
      WsMessageTypes.clientPerformanceMetric,
      {'metricType': 'fps', 'value': '60', 'metadata': 5},
    );
    expect(metric.value, 0.0);
    expect(metric.metadata, {'value': 5});

    final leak = await receive(
      handler.onMemoryLeak,
      WsMessageTypes.clientMemoryLeak,
      {'objectName': 'cache', 'retainedSizeBytes': 2048.5},
    );
    expect(leak.retainedSizeBytes, 2048);
  });

  test('leak types arrive in snake_case or camelCase', () async {
    for (final (raw, type) in [
      ('undisposed_controller', MemoryLeakType.undisposedController),
      ('undisposedStream', MemoryLeakType.undisposedStream),
      ('undisposed_timer', MemoryLeakType.undisposedTimer),
      (
        'undisposed_animation_controller',
        MemoryLeakType.undisposedAnimationController,
      ),
      ('widget_leak', MemoryLeakType.widgetLeak),
      ('growing_collection', MemoryLeakType.growingCollection),
      ('custom', MemoryLeakType.custom),
      ('mystery', MemoryLeakType.custom),
    ]) {
      final leak = await receive(
        handler.onMemoryLeak,
        WsMessageTypes.clientMemoryLeak,
        {'leakType': raw, 'objectName': 'Process memory (RSS)'},
      );
      expect(leak.leakType, type, reason: raw);
    }
  });

  test(
    'a metric the desktop does not know is custom and keeps its label',
    () async {
      Future<PerformanceEntry> metric(Map<String, dynamic> payload) => receive(
        handler.onPerformance,
        WsMessageTypes.clientPerformanceMetric,
        payload,
      );
      final heap = await metric({
        'metricType': 'custom',
        'value': 12.5,
        'label': 'Native heap (MB)',
      });
      expect(heap.metricType, PerformanceMetricType.custom);
      expect(heap.label, 'Native heap (MB)');
      final latency = await metric({'metricType': 'api_latency', 'value': 230});
      expect(latency.metricType, PerformanceMetricType.custom);
      expect(latency.label, 'api_latency');
      final fps = await metric({
        'metricType': 'fps',
        'value': 60,
        'label': 'Main Thread FPS',
      });
      expect(fps.metricType, PerformanceMetricType.fps);
      expect(fps.label, isNull, reason: 'only custom metrics keep a label');
      final memory = await metric({'metricType': 'memory_usage', 'value': 1});
      expect(memory.metricType, PerformanceMetricType.memoryUsage);
    },
  );

  test('custom metrics stay out of the FPS chart and list their latest value '
      'per label', () async {
    final container = ProviderContainer(
      overrides: [wsMessageHandlerProvider.overrideWithValue(handler)],
    );
    addTearDown(container.dispose);
    container.read(selectedDeviceProvider.notifier).select(allDevicesValue);
    container.read(performanceEntriesProvider);
    for (final payload in [
      {'metricType': 'fps', 'value': 60},
      {'metricType': 'custom', 'label': 'Native heap (MB)', 'value': 40},
      {'metricType': 'api_latency', 'value': 230},
      {'metricType': 'custom', 'label': 'Native heap (MB)', 'value': 42},
    ]) {
      server.emit(
        deviceMessage(WsMessageTypes.clientPerformanceMetric, payload),
      );
    }
    await Future<void>.delayed(Duration.zero);

    expect(container.read(fpsHistoryProvider).map((e) => e.value), [60]);
    expect(container.read(latestFpsProvider), 60);
    expect(
      container
          .read(customMetricsProvider)
          .map((label, e) => MapEntry(label, e.value)),
      {'Native heap (MB)': 42, 'api_latency': 230},
    );
  });

  test(
    'a message a handler cannot read is dropped, not the ones after it',
    () async {
      server.emit(
        deviceMessage(WsMessageTypes.clientCustomCommands, {'commands': 'x'}),
      );
      final log = await receive(handler.onLog, WsMessageTypes.clientLog, {
        'message': 'still here',
      });
      expect(log.message, 'still here');
    },
  );
}
