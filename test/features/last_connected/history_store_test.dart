import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:devconnect_manage_tool/features/last_connected/provider/history_store.dart';
import 'package:devconnect_manage_tool/features/last_connected/provider/last_connected_providers.dart';
import 'package:devconnect_manage_tool/models/disconnected_session.dart';
import 'package:devconnect_manage_tool/server/providers/server_providers.dart';

import '../../helpers/fake_ws_server.dart';
import 'sample_session.dart';

void main() {
  late Directory dir;

  setUp(() async => dir = await Directory.systemTemp.createTemp('history'));
  tearDown(() => dir.delete(recursive: true));

  /// The app's History on [dir], as after a start.
  ProviderContainer start() {
    final c = ProviderContainer(
      overrides: [
        wsServerProvider.overrideWithValue(FakeWsServer()),
        historyStoreProvider.overrideWithValue(HistoryStore(() async => dir)),
      ],
    );
    addTearDown(c.dispose);
    c.listen(lastConnectedProvider, (_, _) {});
    return c;
  }

  Future<void> until(bool Function() done) async {
    for (var i = 0; i < 500 && !done(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(done(), isTrue);
  }

  List<String> files() =>
      [for (final f in dir.listSync()) f.uri.pathSegments.last]..sort();

  /// What a session holds, but for when it was written.
  String content(DisconnectedSession s) =>
      jsonEncode(s.toHistoryJson()..remove('exportedAt'));

  test('a session comes back whole after a restart; unreadable files are '
      'skipped and half-written ones dropped', () async {
    final session = sampleSession();
    start().read(lastConnectedProvider.notifier).add(session);
    await until(() => files().contains('${session.id}.json'));
    File('${dir.path}/broken.json').writeAsStringSync('{"format": "dev');
    File(
      '${dir.path}/other.json',
    ).writeAsStringSync(jsonEncode(sampleSession().toHistoryJson()));
    File('${dir.path}/half.json.tmp').writeAsStringSync('{');

    final restarted = start();
    await until(() => restarted.read(lastConnectedProvider).isNotEmpty);

    final back = restarted.read(lastConnectedProvider).single;
    expect(back.id, session.id);
    expect(back.origin, SessionOrigin.reload);
    expect(back.savedAt, session.savedAt);
    expect(back.totalEvents, 14);
    expect(content(back), content(session));
    expect(
      files(),
      ['${session.id}.json', 'broken.json', 'other.json']..sort(),
    );
  });

  test('History keeps the newest $historyMaxSessions sessions, on disk '
      'too, and removing one deletes its file', () async {
    final c = start();
    final history = c.read(lastConnectedProvider.notifier);
    final sessions = [
      for (var i = 0; i < historyMaxSessions + 2; i++)
        sampleSession(savedAt: DateTime(2026, 11, 27, 9, i)),
    ];
    for (final s in sessions) {
      history.add(s);
    }

    final kept = sessions.skip(2).map((s) => s.id).toList();
    expect(c.read(lastConnectedProvider).map((s) => s.id), kept);
    // Disk work runs in order, so the oldest two are written before they're
    // deleted: wait for the end, not for the first time 50 files are there.
    final onDisk = [for (final id in kept) '$id.json']..sort();
    await until(() => files().join('\n') == onDisk.join('\n'));
    expect(files(), onDisk);

    history.removeSession(kept.first);
    await until(() => !files().contains('${kept.first}.json'));
    expect(c.read(lastConnectedProvider), hasLength(historyMaxSessions - 1));
  });
}
