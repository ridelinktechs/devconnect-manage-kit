import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:devconnect_manage_tool/core/preferences/app_preferences.dart';

void main() {
  late Directory dir;
  late File file;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('prefs_test');
    file = File('${dir.path}/preferences.json');
  });
  tearDown(() => dir.delete(recursive: true));

  test('writes fired together leave valid JSON with the latest of each, and '
      'load back', () async {
    final prefs = AppPreferences.at(file);
    await prefs.init();

    await Future.wait([for (var i = 0; i < 50; i++) prefs.set('k${i % 5}', i)]);

    expect(jsonDecode(file.readAsStringSync()), {
      'k0': 45,
      'k1': 46,
      'k2': 47,
      'k3': 48,
      'k4': 49,
    });
    expect(File('${file.path}.tmp').existsSync(), isFalse);
    final reloaded = AppPreferences.at(file);
    await reloaded.init();
    expect(reloaded.get<int>('k4'), 49);
  });

  test('an unreadable file is kept aside, never overwritten', () async {
    file.writeAsStringSync('{"machineId": "abc"');
    final prefs = AppPreferences.at(file);
    await prefs.init();

    expect(prefs.get<String>('machineId'), isNull);
    final kept = dir.listSync().whereType<File>().singleWhere(
      (f) => f.path.contains('preferences.json.corrupt-'),
    );
    await prefs.set('theme', 'dark');

    expect(jsonDecode(file.readAsStringSync()), {'theme': 'dark'});
    expect(kept.readAsStringSync(), '{"machineId": "abc"');
  });
}
