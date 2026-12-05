import 'package:flutter_test/flutter_test.dart';

import 'package:devconnect_manage_tool/core/constants/ws_constants.dart';
import 'package:devconnect_manage_tool/models/network/network_entry.dart';
import 'package:devconnect_manage_tool/server/protocol/dc_message.dart';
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

  test(
    'a command carries its id as correlationId and settles on the ack',
    () async {
      final result = handler.restoreState('dev', {'count': 1});
      final sent = server.sent.single;
      expect(sent.correlationId, sent.id);

      server.emit(
        deviceMessage(WsMessageTypes.clientCommandAck, {
          'command': sent.type,
        }, correlationId: sent.id),
      );
      expect((await result).status, CommandStatus.acked);
    },
  );

  test(
    'a rejection settles the command and reaches onCommandRejected',
    () async {
      final rejected = handler.onCommandRejected.first;
      final result = handler.writeStorage('dev', 'mmkv', 'token', 'x');

      server.emit(
        deviceMessage(WsMessageTypes.clientCommandRejected, {
          'command': WsMessageTypes.serverStorageWrite,
          'reason': 'not_paired',
        }, correlationId: server.sent.single.id),
      );
      final r = await result;
      expect(r.status, CommandStatus.rejected);
      expect(r.reason, 'not_paired');
      final rejection = await rejected;
      expect(rejection.deviceId, 'dev');
      expect(rejection.command, WsMessageTypes.serverStorageWrite);
      expect(rejection.reason, 'not_paired');
    },
  );

  test('a result message settles the command with its payload, and its '
      'stream map carries the correlationId', () async {
    final rows = handler.onDatabaseQueryResult.first;
    final result = handler.queryDatabase('dev', 'app.db', 'select 1');
    final id = server.sent.single.id;

    server.emit(
      deviceMessage(WsMessageTypes.clientDatabaseQueryResult, {
        'rows': [
          [1],
        ],
      }, correlationId: id),
    );
    final r = await result;
    expect(r.status, CommandStatus.result);
    expect(r.payload, {
      'rows': [
        [1],
      ],
    });
    expect((await rows)['correlationId'], id);
  });

  test(
    'an answer from another device is ignored; no answer times out',
    () async {
      final result = handler.sendCommand(
        'dev',
        WsMessageTypes.serverReload,
        const {},
        timeout: const Duration(milliseconds: 50),
      );
      server.emit(
        DCMessage(
          id: 'r',
          type: WsMessageTypes.clientCommandAck,
          deviceId: 'other',
          timestamp: 0,
          payload: const {},
          correlationId: server.sent.single.id,
        ),
      );
      expect((await result).status, CommandStatus.timedOut);
    },
  );

  test('a replay is edited only when something is replaced', () {
    const entry = NetworkEntry(
      id: 'req-1',
      deviceId: 'dev',
      method: 'GET',
      url: 'https://api.x.dev/a',
      startTime: 0,
    );
    handler.replayRequest(entry);
    handler.replayRequest(entry, body: '{"a":1}');

    expect(server.sent.map((m) => m.payload['edited']), [false, true]);
    expect(server.sent.first.payload, isNot(contains('body')));
    expect(server.sent.last.payload, {
      'requestId': 'req-1',
      'method': 'GET',
      'url': 'https://api.x.dev/a',
      'headers': <String, String>{},
      'body': '{"a":1}',
      'edited': true,
      'bodyReplayable': true,
    });
  });

  test('breakpoint rules and resumes go out; hits and timeouts come back '
      'with their device', () async {
    handler.updateBreakpoints('dev', [
      {'id': 'b1', 'enabled': true},
    ]);
    handler.resumeBreakpoint(
      'dev',
      'h1',
      action: 'continue',
      request: {'url': 'https://api.x.dev/b'},
    );
    expect(server.sent.map((m) => m.type), [
      WsMessageTypes.serverBreakpointsUpdate,
      WsMessageTypes.serverBreakpointResume,
    ]);
    expect(server.sent.first.payload, {
      'rules': [
        {'id': 'b1', 'enabled': true},
      ],
    });
    expect(server.sent.last.payload, {
      'hitId': 'h1',
      'action': 'continue',
      'request': {'url': 'https://api.x.dev/b'},
    });

    final hit = handler.onBreakpointHit.first;
    final timeout = handler.onBreakpointTimeout.first;
    server.emit(
      deviceMessage(WsMessageTypes.clientBreakpointHit, {'stage': 'x'}),
    );
    server.emit(
      deviceMessage(WsMessageTypes.clientBreakpointHit, {
        'hitId': 'h1',
        'stage': 'request',
        'deviceId': 'spoofed',
      }),
    );
    server.emit(
      deviceMessage(WsMessageTypes.clientBreakpointTimeout, {'hitId': 'h1'}),
    );
    expect(await hit, {'hitId': 'h1', 'stage': 'request', 'deviceId': 'dev'});
    expect(await timeout, {'hitId': 'h1', 'deviceId': 'dev'});
  });
}
