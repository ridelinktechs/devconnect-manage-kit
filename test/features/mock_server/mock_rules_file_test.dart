import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:devconnect_manage_tool/core/preferences/app_preferences.dart';
import 'package:devconnect_manage_tool/features/mock_server/export/mock_rules_file.dart';
import 'package:devconnect_manage_tool/features/round/provider/round_providers.dart';
import 'package:devconnect_manage_tool/l10n/generated/app_localizations.dart';
import 'package:devconnect_manage_tool/models/round/mock_entry.dart';

final en = lookupS(const Locale('en'));

MockRule _rule(String id, {String url = '/users', int status = 200}) =>
    MockRule(
      id: id,
      name: 'Rule $id',
      method: 'POST',
      urlPattern: url,
      statusCode: status,
      headers: const {'Content-Type': 'application/json'},
      body: '{"ok":true}',
      enabled: id != 'b',
      hitCount: 0,
      updatedAt: 1,
      metadata: const {
        'delayMs': 300,
        'scope': {
          'deviceIds': ['dev'],
        },
      },
    );

void main() {
  tearDown(() => AppPreferences().set('mockRules', null));

  test('saved rules come back in a new session', () {
    final first = ProviderContainer();
    first.read(mockRulesProvider.notifier)
      ..add(_rule('a'))
      ..add(_rule('b'))
      ..toggle('a', false);
    first.dispose();

    final second = ProviderContainer();
    addTearDown(second.dispose);
    final rules = second.read(mockRulesProvider);
    expect(rules.map((r) => r.id), ['a', 'b']);
    expect(rules.first.enabled, isFalse);
    expect(rules.first.metadata?['delayMs'], 300);
  });

  test('a saved list with a broken rule keeps the others', () {
    AppPreferences().set('mockRules', [
      _rule('a').toJson(),
      {'name': 'no id'},
      'junk',
    ]);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(mockRulesProvider).single.id, 'a');
  });

  test('an export imports back as the same rules', () {
    final rules = [_rule('a'), _rule('b', url: r'/orders/\d+', status: 503)];
    final back = decodeMockRules(en, encodeMockRules(rules));
    expect(
      back.map((r) => r.toJson()).toList(),
      rules.map((r) => r.toJson()).toList(),
    );
    expect(
      decodeMockRules(en, jsonEncode([_rule('c').toJson()])).single.id,
      'c',
      reason: 'a bare list of rules reads too',
    );
  });

  test('a file that is not rules says what is wrong', () {
    Matcher says(String text) => throwsA(
      isA<FormatException>().having((e) => e.message, 'message', text),
    );
    expect(() => decodeMockRules(en, 'not json'), throwsFormatException);
    expect(
      () => decodeMockRules(en, '{"rules": 3}'),
      says('No list of rules in the file'),
    );
    expect(
      () => decodeMockRules(en, 
        jsonEncode([
          {'name': 'x'},
        ]),
      ),
      says('Rule 1 has no id'),
    );
    expect(
      () => decodeMockRules(en, jsonEncode([_rule('a', url: '/users/(').toJson()])),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          startsWith('Rule 1 (Rule a): Not a valid regex'),
        ),
      ),
    );
    expect(
      () => decodeMockRules(en, jsonEncode([_rule('a', status: 42).toJson()])),
      says('Rule 1 (Rule a): Use a status code from 100 to 599'),
    );
    expect(
      () => decodeMockRules(en, 
        jsonEncode([_rule('a').toJson(), _rule('a').toJson()]),
      ),
      says('Two rules have the id "a"'),
    );
  });

  test('merging replaces same-id rules in place and adds the rest', () {
    final merged = mergeMockRules(
      [_rule('a'), _rule('b'), _rule('c')],
      [_rule('b', status: 404), _rule('d')],
    );
    expect(merged.map((r) => r.id), ['a', 'b', 'c', 'd']);
    expect(merged[1].statusCode, 404);
  });
}
