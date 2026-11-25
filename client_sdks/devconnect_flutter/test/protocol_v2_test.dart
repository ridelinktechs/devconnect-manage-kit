import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:devconnect_manage_kit/devconnect_manage_kit.dart';
import 'package:devconnect_manage_kit/src/core/host_discovery.dart';
import 'package:devconnect_manage_kit/src/core/pairing.dart';
import 'package:flutter_test/flutter_test.dart';

/// A desktop on a loopback port: says hello, acks the handshake with
/// [ack] (when set), acks chunks and keeps what the app sent.
class _Desktop {
  _Desktop({this.hello = const {}, this.ack});

  final Map<String, dynamic> hello;
  final Map<String, dynamic> Function(Map<String, dynamic> handshake)? ack;
  late final HttpServer _server;
  final sockets = <WebSocket>[];
  final received = <Map<String, dynamic>>[];
  final chunks = <Map<String, dynamic>>[];
  final _arrivals = StreamController<Map<String, dynamic>>.broadcast();

  int get port => _server.port;

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen((request) async {
      final socket = await WebSocketTransformer.upgrade(request);
      sockets.add(socket);
      socket.add(
          jsonEncode({'id': 'h', 'type': 'server:hello', 'payload': hello}));
      final pieces = StringBuffer();
      socket.listen((data) {
        var message = jsonDecode(data as String) as Map<String, dynamic>;
        if (message['type'] == 'client:chunk') {
          final p = message['payload'] as Map<String, dynamic>;
          chunks.add(p);
          pieces.write(p['data']);
          socket.add(jsonEncode({
            'type': 'server:chunk_ack',
            'payload': {'id': p['id']},
          }));
          if (p['last'] != true) return;
          message = jsonDecode(pieces.toString()) as Map<String, dynamic>;
          pieces.clear();
        }
        received.add(message);
        _arrivals.add(message);
        if (message['type'] == 'client:handshake' && ack != null) {
          send('server:handshake_ack',
              ack!(message['payload'] as Map<String, dynamic>));
        }
      });
    });
  }

  Future<void> stop() => _server.close(force: true);

  /// Sends [type] the way the desktop does: `correlationId` = its `id`.
  void send(String type, [Map<String, dynamic>? payload, String id = 'x']) =>
      sockets.last.add(jsonEncode({
        'id': id,
        'type': type,
        'correlationId': id,
        'payload': payload ?? {},
      }));

  /// The first message of [type] received (so far or from now on).
  Future<Map<String, dynamic>> waitFor(String type,
      {bool Function(Map<String, dynamic> message)? where}) {
    bool match(Map<String, dynamic> m) =>
        m['type'] == type && (where?.call(m) ?? true);
    for (final m in received) {
      if (match(m)) return Future.value(m);
    }
    return _arrivals.stream
        .firstWhere(match)
        .timeout(const Duration(seconds: 5));
  }

  Future<void> waitForSockets(int count) async {
    for (var i = 0; i < 100 && sockets.length < count; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(sockets.length, count);
  }
}

void main() {
  group('pairing and trust helpers', () {
    test('match the protocol test vectors', () {
      expect(
        pairingProof('K7QM-2PXA', '3f9a1c0d5e7b2a4c6d8e0f1a2b3c4d5e',
            '6b1f0c2e-9a4d-4e7b-8c3a-2d1e0f9b8a7c'),
        '290e84307398c1ded20cbc494b73574a9d3cf8f7216530bdd26c7baff0b0b0a0',
      );
      expect(pairingProof('123456', 'abc', 'def'),
          '12e8879bca7a402f43d44f46ade0d9a75becd52cc87c786dcec2dd131e6e6994');
      expect(sha256.convert(utf8.encode('abc')).toString(),
          'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
    });

    test('nonces are 32 fresh lowercase hex characters', () {
      final nonce = newNonce();
      expect(nonce, matches(RegExp(r'^[0-9a-f]{32}$')));
      expect(newNonce(), isNot(nonce));
    });

    test('codes are trimmed and upper-cased; proofs compare exactly', () {
      expect(normalizePairingCode(' k7qm-2pxa '), 'K7QM-2PXA');
      expect(normalizePairingCode('  '), isNull);
      expect(proofMatches('ab12', 'ab12'), isTrue);
      expect(proofMatches('ab12', 'ab13'), isFalse);
      expect(proofMatches('ab12', 'ab1'), isFalse);
    });

    test('emulator and USB hosts are loopback, LAN hosts are not', () {
      for (final host in [
        'localhost',
        '127.0.0.1',
        '::1',
        '10.0.2.2',
        '10.0.3.2'
      ]) {
        expect(isLoopbackHost(host), isTrue, reason: host);
      }
      expect(isLoopbackHost('192.168.1.5'), isFalse);
    });

    test('credential headers are masked whatever their case', () {
      final masked = redactHeaders({
        'url': 'https://x.dev',
        'requestHeaders': {
          'Authorization': 'Bearer t',
          'X-API-KEY': 'k',
          'accept': 'json'
        },
        'responseHeaders': {
          'set-cookie': 's=1',
          'Proxy-Authorization': 'p',
          'Cookie': 'c',
          'x-auth-token': 't'
        },
      });
      expect(masked['url'], 'https://x.dev');
      expect(masked['requestHeaders'], {
        'Authorization': '[REDACTED]',
        'X-API-KEY': '[REDACTED]',
        'accept': 'json'
      });
      expect((masked['responseHeaders'] as Map).values.toSet(), {'[REDACTED]'});
    });

    test('reconnects back off from 1 s to 30 s, ±20 %', () {
      for (final (attempt, seconds) in [
        (0, 1),
        (1, 2),
        (2, 4),
        (4, 16),
        (5, 30),
        (40, 30)
      ]) {
        for (final edge in [0.0, 0.999999]) {
          final delay = reconnectDelay(attempt, _Fixed(edge)).inMilliseconds;
          expect(delay, inInclusiveRange(seconds * 800, seconds * 1200));
        }
      }
    });
  });

  group('a session with the desktop', () {
    late _Desktop desktop;
    DevConnectClient? client;

    setUp(() => DevConnectClient.queuedMessages.clear());
    tearDown(() async {
      await client?.disconnect();
      await desktop.stop();
      DevConnectClient.isLoopback = isLoopbackHost;
    });

    Future<DevConnectClient> connect({String? pairingCode}) async {
      await desktop.start();
      return client = await DevConnectClient.init(
        appName: 'test',
        host: '127.0.0.1',
        port: desktop.port,
        auto_: false,
        pairingCode: pairingCode,
      );
    }

    test(
        'over loopback, the handshake carries nonce, capabilities and trust, '
        'and commands are acked, refused or answered', () async {
      desktop = _Desktop(
        hello: {
          'machineId': 'm1',
          'heartbeatMs': 10000,
          'capabilities': ['ack']
        },
        ack: (_) =>
            {'sessionId': 's', 'deviceId': 'device-2', 'heartbeatMs': 10000},
      );
      final app = await connect();
      final handshake = (await desktop.waitFor('client:handshake'))['payload'];
      expect(handshake['nonce'], matches(RegExp(r'^[0-9a-f]{32}$')));
      expect(handshake['trust'], 'loopback');
      expect(handshake['capabilities'], [
        'heartbeat',
        'pairing',
        'correlation',
        'ack',
        'breakpoints',
        'chunk'
      ]);
      expect(handshake['deviceInfo']['osVersion'], isNotEmpty);

      desktop.send('server:network:throttle', {'latencyMs': 0}, 'c1');
      final ack = await desktop.waitFor('client:command_ack');
      expect(ack['correlationId'], 'c1');
      expect(ack['payload'], {'command': 'server:network:throttle'});
      expect(app.deviceId, 'device-2');

      desktop.send('server:dev_menu', {}, 'c2');
      final refused = await desktop.waitFor('client:command_rejected');
      expect(refused['correlationId'], 'c2');
      expect(refused['payload'],
          {'command': 'server:dev_menu', 'reason': 'unsupported'});

      desktop.send('server:custom:command', {'command': 'nope'}, 'c3');
      expect(
          (await desktop.waitFor('client:command_rejected',
              where: (m) => m['correlationId'] == 'c3'))['payload']['reason'],
          'no_handler');

      desktop.send('server:ping', {'t': 42});
      expect((await desktop.waitFor('client:pong'))['payload'], {'t': 42});
    });

    test(
        'with a pairing code, nothing but the handshake goes out before a '
        'valid proof', () async {
      desktop = _Desktop(hello: {'machineId': 'm2'});
      final app = await connect(pairingCode: ' k7qm-2pxa ');
      app.log('early');
      final handshake = (await desktop.waitFor('client:handshake'))['payload'];
      expect(handshake['trust'], 'loopback');
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(desktop.received.map((m) => m['type']), ['client:handshake']);

      desktop.send('server:handshake_ack', {
        'sessionId': 's',
        'deviceId': 'd',
        'pairingProof':
            pairingProof('K7QM-2PXA', handshake['nonce'] as String, 'm2'),
      });
      final log = await desktop.waitFor('client:log');
      expect(log['payload']['message'], 'early');
      expect(app.isConnected, isTrue);
    });

    test('a desktop with a wrong or missing proof is closed and skipped',
        () async {
      desktop = _Desktop(
          hello: {'machineId': 'm3'}, ack: (_) => {'pairingProof': 'f' * 64});
      final app = await connect(pairingCode: 'K7QM-2PXA');
      app.log('secret');
      await desktop.waitFor('client:handshake');
      // The reconnect meets the same desktop and leaves before a handshake.
      await desktop.waitForSockets(2);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(desktop.received.map((m) => m['type']), ['client:handshake']);
      expect(app.isConnected, isFalse);
    });

    test('without trust, commands are refused and credentials masked',
        () async {
      DevConnectClient.isLoopback = (_) => false;
      desktop =
          _Desktop(hello: {'machineId': 'm4'}, ack: (_) => {'sessionId': 's'});
      await connect();
      expect((await desktop.waitFor('client:handshake'))['payload']['trust'],
          'none');

      DevConnectClient.safeReportNetworkStart(
        requestId: 'r1',
        method: 'GET',
        url: 'https://api.x.dev',
        headers: {'Authorization': 'Bearer secret', 'Accept': 'json'},
      );
      final start = await desktop.waitFor('client:network:request_start');
      expect(start['payload']['requestHeaders'],
          {'Authorization': '[REDACTED]', 'Accept': 'json'});

      desktop.send('server:storage:clear', {}, 'c9');
      final refused = await desktop.waitFor('client:command_rejected');
      expect(refused['correlationId'], 'c9');
      expect(refused['payload'],
          {'command': 'server:storage:clear', 'reason': 'not_paired'});
      desktop.send('server:ping', {'t': 1});
      await desktop.waitFor('client:pong');
    });

    test('a long message goes out in acked chunks when the desktop takes them',
        () async {
      desktop = _Desktop(hello: {
        'machineId': 'm5',
        'capabilities': ['chunk']
      }, ack: (_) => {});
      final app = await connect();
      await desktop.waitFor('client:handshake');
      app.display('big', value: 'é' * 300000);
      final display = await desktop.waitFor('client:display');
      expect(display['payload']['value'], 'é' * 300000);
      expect(desktop.chunks.length, greaterThan(1));
      expect(desktop.chunks.map((c) => c['last']).where((last) => last == true),
          hasLength(1));
    });

    test('a desktop silent for three heartbeats is dropped, then reconnected',
        () async {
      desktop = _Desktop(
          hello: {'machineId': 'm6', 'heartbeatMs': 100},
          ack: (_) => {'heartbeatMs': 100});
      await connect();
      await desktop.waitFor('client:handshake');
      await desktop.waitForSockets(2);
    });

    test('disconnect() closes for good', () async {
      desktop = _Desktop(hello: {'machineId': 'm7'}, ack: (_) => {});
      final app = await connect();
      await desktop.waitFor('client:handshake');
      await app.disconnect();
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      expect(desktop.sockets, hasLength(1));
      expect(app.isConnected, isFalse);
    });
  });

  group('discovery', () {
    late HttpServer server;
    var answer = <String, dynamic>{};

    setUp(() async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        request.response.write(jsonEncode(answer));
        await request.response.close();
      });
    });
    tearDown(() => server.close(force: true));

    test('accepts a host only when it answers as the DevConnect desktop',
        () async {
      answer = {'app': 'DevConnect Manage Tool', 'machineId': 'm9'};
      expect(await probeDesktop('127.0.0.1', server.port), 'm9');
      expect(await scanHosts(['127.0.0.1'], server.port, (_, __) => false),
          '127.0.0.1');
      expect(await scanHosts(['127.0.0.1'], server.port, (_, id) => id == 'm9'),
          isNull);

      answer = {'app': 'Some other server'};
      expect(await probeDesktop('127.0.0.1', server.port), isNull);
    });
  });
}

/// A Random whose nextDouble is always [value].
class _Fixed implements Random {
  _Fixed(this.value);
  final double value;
  @override
  double nextDouble() => value;
  @override
  bool nextBool() => false;
  @override
  int nextInt(int max) => 0;
}
