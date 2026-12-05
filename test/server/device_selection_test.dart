import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:devconnect_manage_tool/models/device_info.dart';
import 'package:devconnect_manage_tool/server/providers/server_providers.dart';

import '../helpers/fake_ws_server.dart';

/// A server whose devices can also leave.
class _Server extends FakeWsServer {
  final _gone = StreamController<String>.broadcast(sync: true);

  void disconnect(String deviceId) => _gone.add(deviceId);

  @override
  Stream<String> get onDisconnection => _gone.stream;
}

DeviceInfo _device(String id) => DeviceInfo(
  deviceId: id,
  deviceName: 'Sim $id',
  platform: 'flutter',
  osVersion: 'iOS 18.2',
  appName: 'Demo',
  appVersion: '1.0.0',
);

void main() {
  test('followSelection keeps the pick while it is connected, else the '
      'selection, else the first device', () {
    final a = _device('a'), b = _device('b');
    expect(followSelection([], selected: null, picked: null), isNull);
    expect(followSelection([a, b], selected: null, picked: null), 'a');
    expect(followSelection([a], selected: 'b', picked: 'b'), 'a');
    expect(followSelection([a, b], selected: 'a', picked: 'b'), 'b');
    expect(followSelection([a, b], selected: 'b', picked: null), 'b');
    expect(
      followSelection([], selected: allDevicesValue, picked: allDevicesValue),
      allDevicesValue,
    );
  });

  test('the device the user picked is selected again when it comes '
      'back', () async {
    final server = _Server();
    final c = ProviderContainer(
      overrides: [wsServerProvider.overrideWithValue(server)],
    );
    addTearDown(c.dispose);
    c.listen(autoSelectDeviceProvider, (_, _) {});
    // The device arrives, the selection rebuilds, then it moves.
    Future<void> settle() async {
      await Future<void>.delayed(Duration.zero);
      await c.pump();
      await Future<void>.delayed(Duration.zero);
    }

    server.connect(_device('a'));
    server.connect(_device('b'));
    await settle();
    expect(c.read(selectedDeviceProvider), 'a');

    c.read(selectedDeviceProvider.notifier).select('b');
    server.disconnect('b');
    await settle();
    expect(c.read(selectedDeviceProvider), 'a');

    server.connect(_device('b'));
    await settle();
    expect(c.read(selectedDeviceProvider), 'b');
  });
}
