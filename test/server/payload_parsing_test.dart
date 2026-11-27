import 'package:flutter_test/flutter_test.dart';

import 'package:devconnect_manage_tool/core/constants/ws_constants.dart';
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

  test('a message a handler cannot read is dropped, not the ones after it',
      () async {
    server.emit(
      deviceMessage(WsMessageTypes.clientCustomCommands, {'commands': 'x'}),
    );
    final log = await receive(handler.onLog, WsMessageTypes.clientLog, {
      'message': 'still here',
    });
    expect(log.message, 'still here');
  });
}
