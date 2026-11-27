import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:devconnect_manage_tool/core/constants/ws_constants.dart';
import 'package:devconnect_manage_tool/core/preferences/app_preferences.dart';
import 'package:devconnect_manage_tool/features/breakpoints/provider/breakpoint_providers.dart';
import 'package:devconnect_manage_tool/models/device_info.dart';
import 'package:devconnect_manage_tool/models/network/breakpoint.dart';
import 'package:devconnect_manage_tool/server/protocol/dc_message.dart';
import 'package:devconnect_manage_tool/server/providers/server_providers.dart';
import 'package:devconnect_manage_tool/server/ws_message_handler.dart';

import '../../helpers/fake_ws_server.dart';

/// A [FakeWsServer] whose devices can also disconnect.
class _Server extends FakeWsServer {
  final _gone = StreamController<String>.broadcast(sync: true);

  void disconnect(String deviceId) => _gone.add(deviceId);

  @override
  Stream<String> get onDisconnection => _gone.stream;
}

DeviceInfo _device(String id, {String? trust, bool breakpoints = true}) =>
    DeviceInfo(
      deviceId: id,
      deviceName: 'Device $id',
      platform: 'flutter',
      osVersion: '15',
      appName: 'app',
      appVersion: '1.0.0',
      trust: trust,
      capabilities: [if (breakpoints) 'breakpoints'],
    );

void main() {
  late _Server server;
  late WsMessageHandler handler;
  late ProviderContainer container;

  setUp(() {
    server = _Server();
    handler = WsMessageHandler(server: server);
    container = ProviderContainer(
      overrides: [wsMessageHandlerProvider.overrideWithValue(handler)],
    );
    container.listen(connectedDevicesProvider, (_, _) {});
    container.listen(breakpointSyncProvider, (_, _) {});
    container.listen(breakpointHitsProvider, (_, _) {});
  });
  tearDown(() {
    container.dispose();
    handler.dispose();
    AppPreferences().set('breakpointRules', null);
  });

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  List<String> pushedTo() => [
    for (final (i, m) in server.sent.indexed)
      if (m.type == WsMessageTypes.serverBreakpointsUpdate) server.sentTo[i],
  ];

  test('rules are saved, and only usable ones reach the devices', () {
    final rules = container.read(breakpointRulesProvider.notifier);
    final a = rules.add();
    rules.update(a.copyWith(urlPattern: r'/users/\d+', stage: 'both'));
    final b = rules.add();
    rules.update(b.copyWith(urlPattern: '/broken(', method: 'POST'));

    final next = ProviderContainer();
    addTearDown(next.dispose);
    final saved = next.read(breakpointRulesProvider);
    expect(saved.map((r) => (r.urlPattern, r.stage, r.method)), [
      (r'/users/\d+', 'both', '*'),
      ('/broken(', 'request', 'POST'),
    ]);
    expect(breakpointWireRules(saved), [
      {
        'id': a.id,
        'enabled': true,
        'method': '*',
        'urlPattern': r'/users/\d+',
        'stage': 'both',
      },
    ]);
  });

  test('a saved list with junk keeps the rules it can read', () {
    AppPreferences().set('breakpointRules', [
      {'id': 'b1', 'urlPattern': '/a', 'stage': 'sideways'},
      {'urlPattern': 'no id'},
      42,
    ]);
    final next = ProviderContainer();
    addTearDown(next.dispose);
    final rule = next.read(breakpointRulesProvider).single;
    expect((rule.id, rule.stage, rule.enabled), ('b1', 'request', true));
  });

  test('rules go to trusted devices whose SDK has breakpoints, on connect '
      'and on every change; the pill follows their answer', () async {
    server
      ..connect(_device('local', trust: 'loopback'))
      ..connect(_device('wifi', trust: 'none'))
      ..connect(_device('old', trust: 'loopback', breakpoints: false))
      ..connect(_device('paired', trust: 'pairing'));
    await settle();
    expect(pushedTo(), ['local', 'paired']);

    final rule = container.read(breakpointRulesProvider.notifier).add();
    expect(pushedTo(), hasLength(4));
    expect(server.sent.last.payload, {'rules': const []}, reason: 'no pattern');
    container
        .read(breakpointRulesProvider.notifier)
        .update(rule.copyWith(urlPattern: '/a'));
    expect((server.sent.last.payload['rules'] as List).single['id'], rule.id);

    expect(container.read(breakpointSyncProvider)['local'], isNull);
    server.emit(
      DCMessage(
        id: 'ack',
        type: WsMessageTypes.clientCommandAck,
        deviceId: 'local',
        timestamp: 0,
        payload: const {'command': WsMessageTypes.serverBreakpointsUpdate},
        correlationId: server.sent[server.sentTo.lastIndexOf('local')].id,
      ),
    );
    await settle();
    expect(
      container.read(breakpointSyncProvider)['local']?.status,
      CommandStatus.acked,
    );
  });

  test('a hit waits until resumed, timed out or its device leaves', () async {
    DCMessage hit(String id, {String device = 'dev'}) => DCMessage(
      id: id,
      type: WsMessageTypes.clientBreakpointHit,
      deviceId: device,
      timestamp: 0,
      payload: {
        'hitId': id,
        'ruleId': 'b1',
        'stage': 'request',
        'requestId': 'r-$id',
        'request': {'method': 'post', 'url': 'https://x.dev/a', 'body': '{}'},
      },
    );
    List<String> waiting() => [
      for (final h in container.read(breakpointHitsProvider)) h.hitId,
    ];

    server
      ..emit(hit('h1'))
      ..emit(hit('h2'))
      ..emit(hit('h3', device: 'other'))
      ..emit(
        deviceMessage(WsMessageTypes.clientBreakpointHit, {'stage': 'request'}),
      );
    await settle();
    expect(waiting(), ['h1', 'h2', 'h3'], reason: 'no hitId, no hit');
    expect(container.read(breakpointHitsProvider).first.method, 'POST');

    server.emit(
      deviceMessage(WsMessageTypes.clientBreakpointTimeout, {'hitId': 'h1'}),
    );
    await settle();
    expect(waiting(), ['h2', 'h3']);

    server.disconnect('other');
    await settle();
    expect(waiting(), ['h2']);

    container
        .read(breakpointHitsProvider.notifier)
        .resume(
          container.read(breakpointHitsProvider).single,
          action: 'continue',
          request: {'body': '{"a":1}'},
        );
    expect(waiting(), isEmpty);
    expect(server.sent.last.type, WsMessageTypes.serverBreakpointResume);
    expect(server.sent.last.payload, {
      'hitId': 'h2',
      'action': 'continue',
      'request': {'body': '{"a":1}'},
    });
  });

  test('edits carry only what changed', () {
    const original = {
      'method': 'post',
      'url': 'https://x.dev/a',
      'headers': {'Accept': 'application/json', 'X-Id': 7},
      'body': {'a': 1},
    };
    final headers = {'Accept': 'application/json', 'X-Id': '7'};
    expect(
      breakpointEdits(
        original,
        method: 'POST',
        url: 'https://x.dev/a',
        headers: headers,
        body: '{\n  "a": 1\n}',
      ),
      isEmpty,
    );
    expect(
      breakpointEdits(
        original,
        method: 'PUT',
        url: 'https://x.dev/b',
        headers: {...headers, 'X-New': '1'},
        body: '{"a":2}',
      ),
      {
        'method': 'PUT',
        'url': 'https://x.dev/b',
        'headers': {...headers, 'X-New': '1'},
        'body': '{"a":2}',
      },
    );
    expect(
      breakpointEdits(
        const {'status': 200, 'headers': {}, 'body': 'ok'},
        status: 503,
        headers: const {},
        body: 'ok',
      ),
      {'status': 503},
    );
  });

  test('a hit at the response stage keeps its response', () {
    final hit = BreakpointHit.fromPayload({
      'hitId': 'h',
      'deviceId': 'dev',
      'stage': 'response',
      'request': {'method': 'GET', 'url': 'https://x.dev'},
      'response': {'status': 200, 'body': 'ok'},
    }, now: 5)!;
    expect(
      (hit.stage, hit.response?['status'], hit.receivedAt),
      ('response', 200, 5),
    );
  });
}
