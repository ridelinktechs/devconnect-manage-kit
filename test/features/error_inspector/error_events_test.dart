import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:devconnect_manage_tool/core/constants/ws_constants.dart';
import 'package:devconnect_manage_tool/features/error_inspector/provider/error_providers.dart';
import 'package:devconnect_manage_tool/models/log/error_event.dart';
import 'package:devconnect_manage_tool/server/protocol/dc_message.dart';
import 'package:devconnect_manage_tool/server/providers/server_providers.dart';
import 'package:devconnect_manage_tool/server/ws_message_handler.dart';

import '../../helpers/fake_ws_server.dart';

void main() {
  late FakeWsServer server;
  late WsMessageHandler handler;

  setUp(() {
    server = FakeWsServer();
    handler = WsMessageHandler(server: server);
  });
  tearDown(() => handler.dispose());

  void send(String deviceId, String type, Map<String, dynamic> payload) =>
      server.emit(
        DCMessage(
          id: 'm',
          type: type,
          deviceId: deviceId,
          timestamp: 1,
          payload: payload,
        ),
      );

  ErrorEvent error(
    String deviceId, {
    String? mapId,
    String? bundleName,
    String? buildId,
  }) => ErrorEvent(
    id: 'e',
    deviceId: deviceId,
    platform: ErrorPlatform.js,
    severity: ErrorSeverity.error,
    message: 'boom',
    timestamp: 1,
    mapId: mapId,
    bundleName: bundleName,
    buildId: buildId,
  );

  test(
    'source maps are kept per device and picked by id, bundle and build',
    () {
      void upload(String deviceId, String mapId, String buildId) =>
          send(deviceId, WsMessageTypes.clientSourceMapUpload, {
            'mapId': mapId,
            'map': 'e30=',
            'bundleName': 'main',
            'buildId': buildId,
          });
      upload('a', 'm1', '1');
      upload('a', 'm2', '2');
      upload('b', 'm3', '1');
      List<String> ids(ErrorEvent e) => [
        for (final m in handler.sourceMapsFor(e)) m.id,
      ];

      expect(ids(error('b', mapId: 'm1')), ['m1'], reason: 'named');
      expect(ids(error('a')), ['m2', 'm1'], reason: 'newest first');
      expect(ids(error('a', bundleName: 'main', buildId: '1')), ['m1']);
      expect(ids(error('b')), ['m3'], reason: "not another device's");
      expect(ids(error('c')), isEmpty);

      upload('b', 'm1', '1');
      expect(ids(error('b')), ['m3', 'm1'], reason: 'b sent m1 too');
    },
  );

  test(
    'a crash reported on the next launch is dated when it happened',
    () async {
      final android = handler.onError.first;
      send('a', WsMessageTypes.clientCrash, {
        'platform': 'android',
        'severity': 'crash',
        'message': 'Fatal signal SIGSEGV (11)',
        'metadata': {'isNativeCrash': true, 'crashedAt': 1700000000000},
      });
      expect((await android).timestamp, 1700000000000);

      final flutter = handler.onError.first;
      send('a', WsMessageTypes.clientCrash, {
        'severity': 'crash',
        'runtime': 'native',
        'message': 'Native crash',
        'metadata': {'reason': 'crash_native', 'timestamp': 1690000000000},
      });
      final crash = await flutter;
      expect(crash.timestamp, 1690000000000);
      expect(crash.metadata?['runtime'], 'native');

      final listed = handler.onError.first;
      send('a', WsMessageTypes.clientError, {
        'message': 'boom',
        'metadata': ['retry', 3],
      });
      expect((await listed).metadata, {
        'value': ['retry', 3],
      });
    },
  );

  test('the fatal count follows the device filter, like the total', () async {
    final container = ProviderContainer(
      overrides: [wsMessageHandlerProvider.overrideWithValue(handler)],
    );
    addTearDown(container.dispose);
    container.read(errorEntriesProvider);
    send('a', WsMessageTypes.clientError, {'severity': 'error'});
    send('b', WsMessageTypes.clientError, {'severity': 'fatal'});
    send('b', WsMessageTypes.clientCrash, {'severity': 'crash'});
    await Future<void>.delayed(Duration.zero);

    container.read(selectedDeviceProvider.notifier).select('a');
    expect(container.read(errorCountProvider), 1);
    expect(container.read(fatalErrorCountProvider), 0);
    expect(container.read(crashCountProvider), 0);

    container.read(selectedDeviceProvider.notifier).select('b');
    expect(container.read(errorCountProvider), 2);
    expect(container.read(fatalErrorCountProvider), 2);
    expect(container.read(crashCountProvider), 1);
  });
}
