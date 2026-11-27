import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:devconnect_manage_tool/features/last_connected/presentation/session/session_files.dart';
import 'package:devconnect_manage_tool/models/disconnected_session.dart';

import 'sample_session.dart';

void main() {
  late Directory dir;

  setUp(() async => dir = await Directory.systemTemp.createTemp('sessions'));
  tearDown(() => dir.delete(recursive: true));

  File write(String name, String content) =>
      File('${dir.path}/$name')..writeAsStringSync(content);

  test('an exported session imports back whole, as a new imported '
      'session', () async {
    final session = sampleSession();
    final json =
        jsonDecode(jsonEncode(session.toJson(desktopVersion: '1.2.0')))
            as Map<String, dynamic>;
    expect(json.keys, [
      'format',
      'version',
      'exportedAt',
      'desktopVersion',
      'device',
      'events',
    ]);
    expect(json['format'], 'devconnect-session');
    expect(json['version'], 1);
    expect(json['desktopVersion'], '1.2.0');
    expect((json['events'] as Map).keys, [
      'logs',
      'network',
      'state',
      'storage',
      'errors',
      'display',
      'async',
      'benchmarks',
      'performance',
      'leaks',
      'graphql',
      'websocket',
      'grpc',
      'mockAudit',
    ]);

    final file = write(sessionFileName(session), jsonEncode(json));
    final imported = await readSessionFile(file.path);

    expect(imported.origin, SessionOrigin.imported);
    expect(imported.id, isNot(session.id));
    expect(imported.deviceInfo, session.deviceInfo);
    expect(
      jsonEncode(imported.toJson()['events']),
      jsonEncode(session.toJson()['events']),
    );
  });

  test('the file is named after the app, the device and the time', () {
    expect(
      sessionFileName(sampleSession()),
      'Demo-App-Pixel-9-20261127-101500.devconnect.json',
    );
  });

  test('import refuses what is not a session file, and says why', () async {
    Future<String> refusal(String content) async {
      try {
        await readSessionFile(write('in.json', content).path);
      } on FormatException catch (e) {
        return e.message;
      }
      fail('imported $content');
    }

    final unknownLevel =
        jsonDecode(jsonEncode(sampleSession().toJson()))
            as Map<String, dynamic>;
    (unknownLevel['events'] as Map)['logs'] = [
      {'id': 'l', 'deviceId': 'pixel', 'level': 'loud', 'message': 'x'},
    ];

    expect(await refusal('not json'), isNotEmpty);
    expect(await refusal('[]'), 'Not a DevConnect session file');
    expect(await refusal('{"format": "har"}'), 'Not a DevConnect session file');
    expect(
      await refusal('{"format": "devconnect-session", "version": 2}'),
      'Session file version 2 is not supported',
    );
    expect(
      await refusal(
        '{"format": "devconnect-session", "version": 1, "events": {}}',
      ),
      'The file has no device or no events',
    );
    expect(
      await refusal(jsonEncode(unknownLevel)),
      startsWith('Unreadable session file'),
    );
  });
}
