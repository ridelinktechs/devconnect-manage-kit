import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show PlatformDispatcher;

import 'package:devconnect_manage_kit/devconnect_manage_kit.dart';
import 'package:flutter_test/flutter_test.dart';

// A file of its own: init and the error monitor keep their state for the
// whole isolate. Only initAndRunApp started the monitor, so an app on
// DevConnect.init (the README's other setup) had no Errors tab and no
// native crash reports.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('DevConnect.init reports uncaught errors too', () async {
    PlatformDispatcher.instance.onError = null;
    final errors = StreamController<String>();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      final socket = await WebSocketTransformer.upgrade(request);
      socket
          .add(jsonEncode({'id': 'h', 'type': 'server:hello', 'payload': {}}));
      socket.listen((data) {
        final message = jsonDecode(data as String) as Map<String, dynamic>;
        if (message['type'] == 'client:handshake') {
          socket.add(jsonEncode(
              {'id': 'a', 'type': 'server:handshake_ack', 'payload': {}}));
        }
        if (message['type'] == 'client:error') {
          errors.add((message['payload'] as Map)['message'] as String);
        }
      });
    });

    await DevConnect.init(
      appName: 'test',
      host: '127.0.0.1',
      port: server.port,
      auto_: false,
      autoPerformance: false,
      autoMemoryLeak: false,
      autoBenchmark: false,
    );
    addTearDown(DevConnect.disconnect);
    PlatformDispatcher.instance.onError?.call(
        StateError('from an app that calls init itself'), StackTrace.empty);

    expect(await errors.stream.first.timeout(const Duration(seconds: 10)),
        'Bad state: from an app that calls init itself');
  });
}
