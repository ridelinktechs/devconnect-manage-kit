import 'package:flutter_test/flutter_test.dart';

import 'package:devconnect_manage_tool/core/constants/ws_constants.dart';
import 'package:devconnect_manage_tool/models/network/network_entry.dart';
import 'package:devconnect_manage_tool/server/protocol/dc_message.dart';
import 'package:devconnect_manage_tool/server/ws_message_handler.dart';

import '../helpers/fake_ws_server.dart';

void main() {
  late FakeWsServer server;
  late WsMessageHandler handler;
  late List<NetworkEntry> rows;

  setUp(() {
    server = FakeWsServer();
    handler = WsMessageHandler(server: server);
    rows = [];
    handler.onNetwork.listen(rows.add);
  });
  tearDown(() => handler.dispose());

  Future<String> send(
    String type,
    String requestId, {
    String device = 'dev',
    Map<String, dynamic> extra = const {},
  }) async {
    server.emit(
      DCMessage(
        id: 'm${rows.length}',
        type: type,
        deviceId: device,
        timestamp: 0,
        payload: {'requestId': requestId, 'url': 'https://x.dev/a', ...extra},
      ),
    );
    await Future<void>.delayed(Duration.zero);
    return rows.last.id;
  }

  const start = WsMessageTypes.clientNetworkRequestStart;
  const complete = WsMessageTypes.clientNetworkRequestComplete;

  test('a start and its complete share one row id', () async {
    final a = await send(start, 'req-1');
    expect(await send(complete, 'req-1'), a);
    expect(a, 'req-1');
  });

  test('a finished request\'s id used again starts a new row', () async {
    final first = await send(start, 'req-123');
    await send(complete, 'req-123');
    final second = await send(start, 'req-123');
    expect(second, isNot(first));
    expect(await send(complete, 'req-123'), second);
    expect(
      await send(complete, 'req-123'),
      second,
      reason: 'a repeated complete joins the latest row',
    );
  });

  test('two devices using the same id get rows of their own', () async {
    final a = await send(start, 'req-1', device: 'a');
    final b = await send(start, 'req-1', device: 'b');
    expect(b, isNot(a));
    expect(await send(complete, 'req-1', device: 'b'), b);
    expect(await send(complete, 'req-1', device: 'a'), a);
  });

  test('same-id requests still open pair up oldest first', () async {
    final first = await send(start, 'dup');
    final second = await send(start, 'dup');
    expect(second, isNot(first));
    expect(await send(complete, 'dup'), first);
    expect(await send(complete, 'dup'), second);
  });

  test('a request event says whether its body can be replayed, was cut, or '
      'replays another request', () async {
    await send(
      start,
      'r2',
      extra: {'bodyReplayable': false, 'bodyTruncated': true, 'replayOf': 'r1'},
    );
    final e = rows.single;
    expect(e.requestId, 'r2');
    expect(e.bodyReplayable, isFalse);
    expect(e.bodyTruncated, isTrue);
    expect(e.replayOf, 'r1');

    await send(start, 'r3');
    expect(rows.last.bodyReplayable, isTrue, reason: 'older SDKs say nothing');
    expect(rows.last.bodyTruncated, isFalse);
    expect(rows.last.replayOf, isNull);
  });

  test('odd field types are read, not thrown', () async {
    await send(
      complete,
      'r',
      extra: {
        'statusCode': '200',
        'method': 7,
        'error': {'code': 1},
      },
    );
    expect(rows.single.statusCode, 0);
    expect(rows.single.method, 'GET');
    expect(rows.single.error, '{"code":1}');
  });
}
