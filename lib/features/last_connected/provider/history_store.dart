import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:isolate';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../../models/disconnected_session.dart';

/// Where History keeps its sessions.
final historyStoreProvider = Provider<HistoryStore>(
  (ref) => HistoryStore(
    () async =>
        Directory('${(await getApplicationSupportDirectory()).path}/history'),
  ),
);

/// History's sessions on disk: one `<id>.json` per session, written
/// atomically, one disk operation at a time. Without a directory (no
/// platform, as under `flutter test`) History stays in memory.
class HistoryStore {
  HistoryStore(this._directory);

  final Future<Directory> Function() _directory;
  late final Future<Directory?> _dir = _open();
  Future<void> _queue = Future.value();

  Future<Directory?> _open() async {
    try {
      return await (await _directory()).create(recursive: true);
    } catch (e) {
      developer.log('History stays in memory', name: 'DevConnect', error: e);
      return null;
    }
  }

  /// Runs [op] after every operation asked for before it; null without a
  /// directory.
  Future<T?> _run<T>(Future<T> Function(String dir) op) {
    final result = _queue.then((_) async {
      final dir = await _dir;
      return dir == null ? null : await op(dir.path);
    });
    _queue = result.then((_) {}, onError: (_) {});
    return result;
  }

  /// Every readable session with its file's size, oldest first. Unreadable
  /// files are skipped and logged.
  Future<List<(DisconnectedSession, int)>> load() async =>
      await _run(_readAllIn) ?? const [];

  /// Writes [session]; its file's size, or null when History has no
  /// directory.
  Future<int?> save(DisconnectedSession session) =>
      _run((dir) => _writeIn(dir, session));

  Future<void> delete(String id) => _run((dir) async {
    try {
      final file = File('$dir/$id.json');
      if (await file.exists()) await file.delete();
    } on FileSystemException catch (e) {
      developer.log('History kept $id on disk', name: 'DevConnect', error: e);
    }
  });
}

Future<int> _writeIn(String dir, DisconnectedSession session) =>
    Isolate.run(() {
      final bytes = utf8.encode(jsonEncode(session.toHistoryJson()));
      // A crash mid-write leaves the temp file broken, never the session.
      final tmp = File('$dir/${session.id}.json.tmp')
        ..writeAsBytesSync(bytes, flush: true);
      tmp.renameSync('$dir/${session.id}.json');
      return bytes.length;
    });

Future<List<(DisconnectedSession, int)>> _readAllIn(String dir) =>
    Isolate.run(() => _readAll(dir));

List<(DisconnectedSession, int)> _readAll(String dir) {
  final sessions = <(DisconnectedSession, int)>[];
  for (final file in Directory(dir).listSync().whereType<File>()) {
    final name = file.uri.pathSegments.last;
    try {
      if (name.endsWith('.tmp')) {
        file.deleteSync();
      } else if (name.endsWith('.json')) {
        final bytes = file.readAsBytesSync();
        final session = DisconnectedSession.fromJson(
          jsonDecode(utf8.decode(bytes)),
        );
        // Deleting the session deletes `<id>.json`, so it must be this file.
        if (name != '${session.id}.json') {
          throw FormatException('holds session ${session.id}');
        }
        sessions.add((session, bytes.length));
      }
    } catch (e) {
      developer.log(
        'skipped History file ${file.path}',
        name: 'DevConnect',
        error: e,
      );
    }
  }
  return sessions..sort((a, b) => a.$1.savedAt.compareTo(b.$1.savedAt));
}
