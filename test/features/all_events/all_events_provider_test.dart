import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:devconnect_manage_tool/core/constants/ws_constants.dart';
import 'package:devconnect_manage_tool/features/all_events/provider/all_events_provider.dart';
import 'package:devconnect_manage_tool/features/console/provider/console_providers.dart';
import 'package:devconnect_manage_tool/l10n/generated/app_localizations.dart';
import 'package:devconnect_manage_tool/models/display/display_entry.dart';
import 'package:devconnect_manage_tool/models/state/state_change.dart';
import 'package:devconnect_manage_tool/server/protocol/dc_message.dart';
import 'package:devconnect_manage_tool/server/providers/server_providers.dart';
import 'package:devconnect_manage_tool/server/ws_message_handler.dart';

import '../../helpers/fake_ws_server.dart';

void main() {
  late FakeWsServer server;
  late WsMessageHandler handler;
  late ProviderContainer container;
  var seq = 0;

  setUp(() {
    server = FakeWsServer();
    handler = WsMessageHandler(server: server);
    container = ProviderContainer(
      overrides: [wsMessageHandlerProvider.overrideWithValue(handler)],
    );
    container.read(allEventsProvider);
  });
  tearDown(() {
    container.dispose();
    handler.dispose();
  });

  Future<void> send(String type, int at, Map<String, dynamic> payload) {
    server.emit(
      DCMessage(
        id: 'm${seq++}',
        type: type,
        deviceId: 'dev',
        timestamp: at,
        payload: payload,
      ),
    );
    return Future<void>.delayed(Duration.zero);
  }

  Future<void> log(String message, int at) =>
      send(WsMessageTypes.clientLog, at, {'message': message});

  Future<void> request(String type, int at, {int? status}) => send(type, at, {
    'requestId': 'r1',
    'method': 'GET',
    'url': 'https://api.example.com/users',
    'startTime': at,
    'statusCode': ?status,
  });

  List<UnifiedEvent> events() => container.read(allEventsProvider);
  List<String> titles() => [for (final e in events()) e.title];

  test('events of one millisecond keep the order they came in', () async {
    await log('a', 100);
    await send(WsMessageTypes.clientStorageOperation, 100, {
      'storageType': 'mmkv',
      'key': 'token',
      'operation': 'write',
    });
    await request(WsMessageTypes.clientNetworkRequestStart, 100);
    await log('b', 100);
    const order = ['a', 'WRITE token', 'GET /users', 'b'];
    expect(titles(), order);

    await request(
      WsMessageTypes.clientNetworkRequestComplete,
      100,
      status: 200,
    );
    expect(titles(), order, reason: 'an update keeps its place');
    expect(events()[2].subtitle, startsWith('200'));

    await log('late', 50);
    await log('c', 100);
    expect(titles(), ['late', ...order, 'c'], reason: 'late ones go in place');

    container.invalidate(allEventsProvider);
    expect(titles(), ['late', ...order, 'c'], reason: 'a rebuild agrees');
    await log('d', 100);
    expect(titles(), ['late', ...order, 'c', 'd']);
  });

  test('entries leaving a source leave All Events', () async {
    await log('a', 1);
    await log('b', 2);
    await send(WsMessageTypes.clientStorageOperation, 3, {
      'storageType': 'mmkv',
      'key': 'k',
    });
    container.read(consoleEntriesProvider.notifier).clear();
    expect(titles(), ['READ k']);
  });

  test('a subtitle is shown in the reader\'s language', () {
    final fr = lookupS(const Locale('fr'));
    UnifiedEvent event(Object raw) => UnifiedEvent(
      type: EventType.state,
      id: 'e',
      deviceId: 'dev',
      timestamp: 0,
      title: 't',
      subtitle: 'stored',
      rawData: raw,
    );
    const display = DisplayEntry(id: 'd', deviceId: 'dev', name: 'n', timestamp: 0);
    final change = StateChange(
      id: 's',
      deviceId: 'dev',
      stateManagerType: 'redux',
      actionName: 'inc',
      diff: const [StateDiffEntry(path: 'n', operation: 'update')],
      timestamp: 0,
    );

    expect(eventSubtitle(fr, event(change)), 'redux - 1 changement');
    expect(eventSubtitle(fr, event(display)), 'affichage personnalisé');
    expect(eventSubtitle(fr, event(display.copyWith(preview: 'p'))), 'stored');
  });
}
