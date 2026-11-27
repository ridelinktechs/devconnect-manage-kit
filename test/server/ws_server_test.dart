import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:devconnect_manage_tool/core/constants/ws_constants.dart';
import 'package:devconnect_manage_tool/core/preferences/app_preferences.dart';
import 'package:devconnect_manage_tool/core/providers/app_version_provider.dart';
import 'package:devconnect_manage_tool/models/device_info.dart';
import 'package:devconnect_manage_tool/server/providers/server_providers.dart';
import 'package:devconnect_manage_tool/server/ws_server.dart';

void main() {
  late WsServer server;
  final sockets = <WebSocket>[];

  setUp(() async {
    server = WsServer();
    await server.start(port: 0);
  });
  tearDown(() async {
    for (final s in sockets) {
      await s.close();
    }
    sockets.clear();
    await server.stop();
  });

  /// The frames each test socket received, decoded.
  final frames = <WebSocket, Stream<Map<String, dynamic>>>{};

  /// The `server:handshake_ack` payload each test socket got.
  final acks = <WebSocket, Map<String, dynamic>>{};

  /// Connects from this machine (like a simulator or emulator), sends the
  /// [before] frames, then handshakes as [deviceId] with [info] added to
  /// its deviceInfo and [handshake] to the payload; returns once acked.
  Future<WebSocket> connect(
    String deviceId, {
    String deviceName = 'iPhone',
    String osVersion = 'iOS 18.0',
    Map<String, dynamic> info = const {},
    Map<String, dynamic> handshake = const {},
    List<Map<String, dynamic>> before = const [],
  }) async {
    final ws = await WebSocket.connect('ws://127.0.0.1:${server.port}');
    sockets.add(ws);
    // Stays subscribed, so a close from the server lands.
    final stream = ws
        .map((data) => jsonDecode(data as String) as Map<String, dynamic>)
        .asBroadcastStream();
    frames[ws] = stream;
    final ack = stream.firstWhere(
      (m) => m['type'] == WsMessageTypes.serverHandshakeAck,
    );
    for (final frame in before) {
      ws.add(jsonEncode(frame));
    }
    ws.add(
      jsonEncode({
        'id': deviceId,
        'type': WsMessageTypes.clientHandshake,
        'deviceId': deviceId,
        'timestamp': 0,
        'payload': {
          'deviceInfo': {
            'deviceId': deviceId,
            'deviceName': deviceName,
            'platform': 'react_native',
            'osVersion': osVersion,
            'appName': 'okicom',
            'appVersion': '1.0.0',
            ...info,
          },
          ...handshake,
        },
      }),
    );
    acks[ws] =
        (await ack.timeout(const Duration(seconds: 5)))['payload']
            as Map<String, dynamic>;
    return ws;
  }

  Map<String, dynamic> log(String id, String deviceId) => {
    'id': id,
    'type': WsMessageTypes.clientLog,
    'deviceId': deviceId,
    'timestamp': 0,
    'payload': {'message': id},
  };

  Future<List<DeviceInfo>> handshakes(int n) =>
      server.onConnection.take(n).toList().timeout(const Duration(seconds: 5));

  test('server:hello and the HTTP reply carry the app version', () async {
    server.version = '9.9.9';
    final ws = await WebSocket.connect('ws://127.0.0.1:${server.port}');
    sockets.add(ws);
    final hello = jsonDecode(await ws.first as String) as Map<String, dynamic>;
    expect(hello['type'], WsMessageTypes.serverHello);
    expect((hello['payload'] as Map)['version'], '9.9.9');
    expect((hello['payload'] as Map)['heartbeatMs'], 10000);
    expect((hello['payload'] as Map)['capabilities'], [
      'heartbeat',
      'pairing',
      'correlation',
      'ack',
      'breakpoints',
      'chunk',
    ]);

    final client = HttpClient();
    addTearDown(client.close);
    final res = await (await client.get('127.0.0.1', server.port, '/')).close();
    final info = jsonDecode(await res.transform(utf8.decoder).join()) as Map;
    expect(info['version'], '9.9.9');
  });

  test('the server takes the version of the running app', () async {
    final container = ProviderContainer(
      overrides: [appVersionProvider.overrideWith((_) async => '9.9.9')],
    );
    addTearDown(container.dispose);
    final s = container.read(wsServerProvider);
    await container.read(appVersionProvider.future);
    await Future<void>.delayed(Duration.zero);
    expect(s.version, '9.9.9');
  });

  test('two devices of one app on this machine both stay connected', () async {
    final connected = handshakes(2);
    await connect('ios');
    await connect(
      'android',
      deviceName: 'sdk_gphone64_arm64',
      osVersion: 'Android 35',
    );
    await connected;
    // Let any close the server sends reach the sockets.
    await Future<void>.delayed(const Duration(milliseconds: 100));

    expect(server.connections.keys, unorderedEquals(['ios', 'android']));
    expect(sockets.map((s) => s.closeCode), [null, null]);
  });

  test('the same device reconnecting replaces its old socket', () async {
    var connected = handshakes(1);
    final old = await connect('ios');
    await connected;
    connected = handshakes(1);
    await connect('ios'); // app reload: new socket, same deviceId
    await connected;
    await old.done.timeout(const Duration(seconds: 5));

    expect(server.connections.keys, ['ios']);
    expect(old.closeCode, isNotNull);
  });

  test('a reload that comes back with a new id replaces the old one', () async {
    // Old SDKs pick a new deviceId on every launch.
    var connected = handshakes(1);
    final old = await connect('ios-launch-1');
    await connected;
    connected = handshakes(1);
    await connect('ios-launch-2');
    await connected;
    await old.done.timeout(const Duration(seconds: 5));

    expect(server.connections.keys, ['ios-launch-2']);
  });

  test('apps that report an sdkVersion are never merged by their looks', () async {
    final connected = handshakes(2);
    await connect('launch-1', info: {'sdkVersion': '2.0.0'});
    await connect('launch-2', info: {'sdkVersion': '2.0.0'});
    await connected;
    await Future<void>.delayed(const Duration(milliseconds: 100));

    expect(server.connections.keys, unorderedEquals(['launch-1', 'launch-2']));
  });

  test('the ack proves the pairing code and the device keeps its trust and '
      'capabilities', () async {
    await AppPreferences().set(
      'machineId',
      '6b1f0c2e-9a4d-4e7b-8c3a-2d1e0f9b8a7c',
    );
    server.pairingCode = 'K7QM-2PXA';
    final ws = await connect(
      'ios',
      handshake: {
        'nonce': '3f9a1c0d5e7b2a4c6d8e0f1a2b3c4d5e',
        'capabilities': ['heartbeat', 'pairing', 7],
        'trust': 'pairing',
      },
    );

    expect(acks[ws], {
      'sessionId': isA<String>(),
      'deviceId': 'ios',
      'heartbeatMs': 10000,
      'pairingProof':
          '290e84307398c1ded20cbc494b73574a9d3cf8f7216530bdd26c7baff0b0b0a0',
    });
    final device = server.connections['ios']!.deviceInfo;
    expect(device.trust, 'pairing');
    expect(device.capabilities, ['heartbeat', 'pairing']);

    final old = await connect('old', deviceName: 'Pixel', handshake: {
      'trust': 'root',
    });
    expect(acks[old], isNot(contains('pairingProof')));
    expect(server.connections['old']!.deviceInfo.trust, isNull);
    expect(server.connections['old']!.deviceInfo.capabilities, isEmpty);
  });

  test('another device claiming an id in use gets a suffix that its '
      'messages carry; messages before a handshake are dropped', () async {
    final first = await connect('dup');
    final second = await connect(
      'dup',
      deviceName: 'Pixel 8',
      before: [log('early', 'dup')],
    );
    final third = await connect('dup', deviceName: 'Galaxy S24');

    expect(acks[first]!['deviceId'], 'dup');
    expect(acks[second]!['deviceId'], 'dup-2');
    expect(acks[third]!['deviceId'], 'dup-3');
    expect(server.connections.keys, unorderedEquals(['dup', 'dup-2', 'dup-3']));
    expect(server.connections['dup-2']!.deviceInfo.deviceName, 'Pixel 8');

    final received = server.onMessage.first;
    second.add(jsonEncode(log('late', 'dup')));
    final message = await received.timeout(const Duration(seconds: 5));
    expect(message.id, 'late');
    expect(message.deviceId, 'dup-2');
    expect(sockets.map((s) => s.closeCode), [null, null, null]);
  });

  test('the heartbeat pings devices that support it and drops the silent '
      'ones', () async {
    await server.stop();
    server = WsServer(
      heartbeatInterval: const Duration(milliseconds: 50),
      heartbeatTimeout: const Duration(milliseconds: 1500),
    );
    await server.start(port: 0);
    final gone = server.onDisconnection.first;

    final silent = await connect(
      'silent',
      handshake: {
        'capabilities': ['heartbeat'],
      },
    );
    final answering = await connect(
      'answering',
      deviceName: 'Pixel',
      handshake: {
        'capabilities': ['heartbeat'],
      },
    );
    frames[answering]!.listen((m) {
      if (m['type'] != WsMessageTypes.serverPing) return;
      answering.add(
        jsonEncode({
          'id': 'pong',
          'type': WsMessageTypes.clientPong,
          'deviceId': 'answering',
          'timestamp': 0,
          'payload': {'t': (m['payload'] as Map)['t']},
        }),
      );
    });
    final old = await connect('old', deviceName: 'Galaxy');
    var oldPinged = false;
    frames[old]!.listen((m) {
      if (m['type'] == WsMessageTypes.serverPing) oldPinged = true;
    });

    final ping = await frames[silent]!
        .firstWhere((m) => m['type'] == WsMessageTypes.serverPing)
        .timeout(const Duration(seconds: 5));
    expect((ping['payload'] as Map)['t'], isA<int>());
    expect(await gone.timeout(const Duration(seconds: 5)), 'silent');
    await silent.done.timeout(const Duration(seconds: 5));
    await Future<void>.delayed(const Duration(milliseconds: 1600));

    expect(server.connections.keys, unorderedEquals(['answering', 'old']));
    expect(old.closeCode, isNull);
    expect(oldPinged, isFalse);
  });

  test('stopping the server disconnects every device', () async {
    await connect('ios');
    await connect('android', deviceName: 'Pixel');
    final gone = server.onDisconnection.take(2).toList();

    await server.stop();

    expect(
      await gone.timeout(const Duration(seconds: 5)),
      unorderedEquals(['ios', 'android']),
    );
    expect(server.connections, isEmpty);
  });

  test('a message sent in chunks arrives whole, each chunk acked', () async {
    final connected = handshakes(1);
    final ws = await connect('ios');
    await connected;
    final acks = <Object?>[];
    frames[ws]!.listen((message) {
      if (message['type'] == WsMessageTypes.serverChunkAck) {
        acks.add((message['payload'] as Map)['id']);
      }
    });
    final text = 'ą' * 2500;
    final json = jsonEncode({
      'id': 'm1',
      'type': 'client:log',
      'deviceId': 'ios',
      'timestamp': 0,
      'payload': {'message': text},
    });
    final received = server.onMessage.first;

    for (var at = 0; at < json.length; at += 1000) {
      final end = at + 1000 < json.length ? at + 1000 : json.length;
      ws.add(
        jsonEncode({
          'type': WsMessageTypes.clientChunk,
          'payload': {
            'id': 'c1',
            'data': json.substring(at, end),
            'last': end == json.length,
          },
        }),
      );
    }

    final message = await received.timeout(const Duration(seconds: 5));
    expect(message.payload['message'], text);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(acks, List.filled((json.length / 1000).ceil(), 'c1'));
  });
}
