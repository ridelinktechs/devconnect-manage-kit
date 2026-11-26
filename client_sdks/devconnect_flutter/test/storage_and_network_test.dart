import 'dart:io';

import 'package:devconnect_manage_kit/devconnect_manage_kit.dart';
import 'package:flutter_test/flutter_test.dart';

/// The bits of SharedPreferences the wrapper relies on.
class _FakePrefs {
  final Map<String, Object> values = {'token': 'abc', 'launches': 3};
  Set<String> getKeys() => values.keys.toSet();
  Object? get(String key) => values[key];
  Future<bool> setString(String k, String v) async => _put(k, v);
  Future<bool> setInt(String k, int v) async => _put(k, v);
  Future<bool> setDouble(String k, double v) async => _put(k, v);
  Future<bool> setBool(String k, bool v) async => _put(k, v);
  Future<bool> setStringList(String k, List<String> v) async => _put(k, v);
  Future<bool> remove(String k) async => values.remove(k) != null;
  Future<bool> clear() async {
    values.clear();
    return true;
  }

  bool _put(String k, Object v) {
    values[k] = v;
    return true;
  }
}

void main() {
  tearDown(() => DevConnectClient.setNetworkConditions());

  test('offline fails requests like a device without network', () async {
    DevConnectClient.setNetworkConditions(offline: true);
    await expectLater(
      DevConnectClient.applyNetworkConditions(Uri.parse('https://api.x.dev/a')),
      throwsA(isA<SocketException>()),
    );
  });

  test('latency holds requests back', () async {
    DevConnectClient.setNetworkConditions(latencyMs: 120);
    final watch = Stopwatch()..start();
    await DevConnectClient.applyNetworkConditions(Uri.parse('https://x.dev'));
    expect(watch.elapsedMilliseconds, greaterThanOrEqualTo(100));
  });

  test('wrapped SharedPreferences can be listed and edited', () async {
    final prefs = _FakePrefs();
    DevConnectSharedPreferences.wrap(prefs);
    final adapter = DevConnectClient.storages['shared_preferences']!;

    expect(await adapter.getAll(), {'token': 'abc', 'launches': 3});
    await adapter.set('launches', 4);
    await adapter.set('ratio', 0.5);
    await adapter.set('flags', ['a', 1]);
    await adapter.set('profile', {'id': 7});
    await adapter.remove('token');
    expect(prefs.values, {
      'launches': 4,
      'ratio': 0.5,
      'flags': ['a', '1'],
      'profile': '{"id":7}',
    });
    await adapter.clear();
    expect(prefs.values, isEmpty);
  });

  test('an edit keeps the type the key holds, so typed getters still work',
      () async {
    final prefs = _FakePrefs()
      ..values.addAll({'ratio': 0.5, 'name': 'Ada', 'dark': false});
    DevConnectSharedPreferences.wrap(prefs);
    final adapter = DevConnectClient.storages['shared_preferences']!;

    await adapter.set('ratio', 2);
    await adapter.set('launches', '7');
    await adapter.set('name', 5);
    await adapter.set('dark', 'true');
    expect(prefs.values['ratio'], isA<double>().having((v) => v, 'value', 2.0));
    expect(prefs.values['launches'], 7);
    expect(prefs.values['name'], '5');
    expect(prefs.values['dark'], isTrue);
    await expectLater(
        Future.sync(() => adapter.set('launches', 'many')), throwsFormatException);
    await expectLater(
        Future.sync(() => adapter.set('launches', 2.5)), throwsFormatException);
  });

  test('secure storage values are reported as ***, as secure_storage',
      () async {
    DevConnectClient.queuedMessages.clear();
    final storage = DevConnectSecureStorage.wrap(_FakeSecureStorage());
    await storage.write(key: 'token', value: 'abc123');
    await storage.readAll();
    DevConnect.secureStorageReporter().reportRead('pin', value: '1234');
    final ops = [
      for (final m in DevConnectClient.queuedMessages)
        m['payload'] as Map<String, dynamic>,
    ];
    expect(ops.map((o) => o['storageType']).toSet(), {'secure_storage'});
    expect(ops.map((o) => o['value']), [
      '***',
      {'token': '***'},
      '***',
    ]);
  });
}

/// The bits of FlutterSecureStorage the wrapper relies on.
class _FakeSecureStorage {
  final values = <String, String>{};
  Future<void> write({required String key, required String? value}) async =>
      values[key] = value!;
  Future<Map<String, String>> readAll() async => Map.of(values);
}
