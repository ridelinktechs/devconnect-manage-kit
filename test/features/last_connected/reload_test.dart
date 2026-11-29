import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';

import 'package:devconnect_manage_tool/core/constants/ws_constants.dart';
import 'package:devconnect_manage_tool/core/preferences/app_preferences.dart';
import 'package:devconnect_manage_tool/features/console/provider/console_providers.dart';
import 'package:devconnect_manage_tool/features/error_inspector/provider/error_providers.dart';
import 'package:devconnect_manage_tool/features/last_connected/provider/history_store.dart';
import 'package:devconnect_manage_tool/features/last_connected/provider/last_connected_providers.dart';
import 'package:devconnect_manage_tool/features/network_inspector/provider/network_providers.dart';
import 'package:devconnect_manage_tool/models/device_info.dart';
import 'package:devconnect_manage_tool/models/disconnected_session.dart';
import 'package:devconnect_manage_tool/server/protocol/dc_message.dart';
import 'package:devconnect_manage_tool/server/providers/server_providers.dart';

import '../../helpers/fake_ws_server.dart';

/// A server whose devices can also leave.
class _Server extends FakeWsServer {
  final _gone = StreamController<String>.broadcast(sync: true);

  void disconnect(String deviceId) => _gone.add(deviceId);

  @override
  Stream<String> get onDisconnection => _gone.stream;
}

DeviceInfo _device(String id) => DeviceInfo(
  deviceId: id,
  deviceName: 'iPhone $id',
  platform: 'flutter',
  osVersion: 'iOS 18.2',
  appName: 'Demo',
  appVersion: '1.0.0',
  // Every simulator on a Mac shares this IP.
  clientIp: '127.0.0.1',
);

/// The app's providers on a fake server, with History in memory;
/// [settle] lets what was sent arrive.
class _App {
  _App(this.settle) {
    // Listening from the start, as the app does.
    for (final p in <ProviderListenable<Object?>>[
      lastConnectedProvider,
      consoleEntriesProvider,
      networkEntriesProvider,
      errorEntriesProvider,
    ]) {
      c.listen(p, (_, _) {});
    }
  }

  final Future<void> Function() settle;
  final server = _Server();
  late final c = ProviderContainer(
    overrides: [
      wsServerProvider.overrideWithValue(server),
      historyStoreProvider.overrideWithValue(
        HistoryStore(() async => throw const FileSystemException('none')),
      ),
    ],
  );
  var _seq = 0;

  void dispose() {
    c.dispose();
    AppPreferences().set('clearOnReload', null);
  }

  Future<void> connect(String id) {
    server.connect(_device(id));
    return settle();
  }

  Future<void> reload(String id) async {
    server.disconnect(id);
    await settle();
    await connect(id);
  }

  Future<void> send(String deviceId, String type, Map<String, dynamic> p) {
    server.emit(
      DCMessage(
        id: 'm${_seq++}',
        type: type,
        deviceId: deviceId,
        timestamp: 1763600000000 + _seq,
        payload: p,
      ),
    );
    return settle();
  }

  /// A log, a request and an error from [deviceId].
  Future<void> activity(String deviceId) async {
    await send(deviceId, WsMessageTypes.clientLog, {
      'level': 'info',
      'message': 'hello from $deviceId',
    });
    await send(deviceId, WsMessageTypes.clientNetworkRequestComplete, {
      'requestId': 'r-$deviceId',
      'method': 'GET',
      'url': 'https://api.example.com/$deviceId',
      'statusCode': 200,
    });
    await send(deviceId, WsMessageTypes.clientError, {
      'platform': 'ios',
      'severity': 'error',
      'message': 'boom on $deviceId',
    });
  }
}

void main() {
  _App app() {
    final app = _App(() => Future<void>.delayed(Duration.zero));
    addTearDown(app.dispose);
    return app;
  }

  test('with "Clear data when an app reloads" off, a reloading app keeps '
      'its data after an "App reloaded" line, and nothing goes to '
      'History', () async {
    final a = app();
    await a.connect('a');
    await a.activity('a');

    await a.reload('a');
    // Its socket replaced without a disconnect: a reload as well.
    await a.connect('a');

    final logs = a.c.read(consoleEntriesProvider);
    expect(logs.map((e) => e.message), [
      'hello from a',
      reloadMarkerMessage,
      reloadMarkerMessage,
    ]);
    expect(logs.last.tag, 'devconnect');
    expect(logs.last.deviceId, 'a');
    expect(a.c.read(networkEntriesProvider), hasLength(1));
    expect(a.c.read(lastConnectedProvider), isEmpty);
  });

  test("with it on, only the reloading app's data moves to History; the "
      'other app keeps its own', () async {
    final a = app();
    a.c.read(clearOnReloadProvider.notifier).set(true);
    await a.connect('a');
    await a.connect('b');
    await a.activity('a');
    await a.activity('b');

    await a.reload('a');

    final session = a.c.read(lastConnectedProvider).single;
    expect(session.origin, SessionOrigin.reload);
    expect(session.deviceInfo.deviceId, 'a');
    expect(session.logs.single.message, 'hello from a');
    expect(session.networkEntries.single.url, 'https://api.example.com/a');
    expect(session.errors.single.message, 'boom on a');
    expect(a.c.read(consoleEntriesProvider).map((e) => e.deviceId), ['b']);
    expect(a.c.read(networkEntriesProvider).map((e) => e.deviceId), ['b']);
    expect(a.c.read(errorEntriesProvider).map((e) => e.deviceId), ['b']);
  });

  test('History keeps a session when its device, or another app on the '
      'same IP, connects again', () async {
    final a = app();
    a.c
        .read(lastConnectedProvider.notifier)
        .add(
          DisconnectedSession(
            deviceInfo: _device('a'),
            savedAt: DateTime(2026),
          ),
        );

    await a.connect('b');
    await a.connect('a');

    expect(a.c.read(lastConnectedProvider), hasLength(1));
  });

  testWidgets('an app that stays away is saved to History once; with clear '
      'on reload on, coming back just clears its data', (tester) async {
    final a = _App(tester.pump);
    addTearDown(a.dispose);
    a.c.read(clearOnReloadProvider.notifier).set(true);
    await a.connect('a');
    await a.activity('a');

    a.server.disconnect('a');
    await tester.pump(const Duration(seconds: 16));
    final saved = a.c.read(lastConnectedProvider).single;
    expect(saved.origin, SessionOrigin.disconnect);
    expect(saved.logs.single.message, 'hello from a');

    await a.connect('a');

    expect(a.c.read(lastConnectedProvider), [saved]);
    expect(a.c.read(consoleEntriesProvider), isEmpty);
    expect(a.c.read(networkEntriesProvider), isEmpty);
  });

  testWidgets('with it off, an app that stays away twice gets a second '
      'session with only what came after the first', (tester) async {
    final a = _App(tester.pump);
    addTearDown(a.dispose);
    await a.connect('a');
    await a.activity('a');
    a.server.disconnect('a');
    await tester.pump(const Duration(seconds: 16));

    await a.connect('a');
    await a.send('a', WsMessageTypes.clientLog, {
      'level': 'info',
      'message': 'second run',
    });
    a.server.disconnect('a');
    await tester.pump(const Duration(seconds: 16));

    final sessions = a.c.read(lastConnectedProvider);
    expect(sessions, hasLength(2));
    expect(sessions.first.logs.map((e) => e.message), ['hello from a']);
    expect(sessions.last.logs.map((e) => e.message), [
      reloadMarkerMessage,
      'second run',
    ]);
    expect(sessions.last.networkEntries, isEmpty);
    expect(sessions.last.errors, isEmpty);
    expect(a.c.read(consoleEntriesProvider), hasLength(3));
  });
}
