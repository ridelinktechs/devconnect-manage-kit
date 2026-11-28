import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:devconnect_manage_tool/features/mock_server/presentation/editor/rule_draft.dart';
import 'package:devconnect_manage_tool/features/mock_server/presentation/shared/rule_templates.dart';
import 'package:devconnect_manage_tool/l10n/generated/app_localizations.dart';
import 'package:devconnect_manage_tool/models/network/network_entry.dart';

NetworkEntry _response({Object? body = const {'id': 42}}) => NetworkEntry(
  id: 'r',
  deviceId: 'dev',
  method: 'get',
  url: 'https://api.x.dev:8443/users/42?expand=1',
  statusCode: 404,
  responseHeaders: const {
    'Content-Type': 'application/json',
    'Content-Length': '9',
    'content-encoding': 'gzip',
    'X-Trace': 'abc',
  },
  responseBody: body,
  startTime: 0,
  isComplete: true,
);

void main() {
  test('the pattern matches the request\'s host and path with any query, '
      'and nothing else', () {
    final pattern = mockPatternFor('https://api.x.dev:8443/users/42?expand=1');
    expect(pattern, r'^https?://api\.x\.dev:8443/users/42(\?.*)?$');
    final re = RegExp(pattern);
    expect(re.hasMatch('https://api.x.dev:8443/users/42'), isTrue);
    expect(re.hasMatch('http://api.x.dev:8443/users/42?page=2'), isTrue);
    expect(re.hasMatch('https://api.x.dev:8443/users/420'), isFalse);
    expect(re.hasMatch('https://apixdev:8443/users/42'), isFalse);
    expect(
      re.hasMatch('https://evil.dev/?next=https://api.x.dev:8443/users/42'),
      isFalse,
    );
  });

  test('a rule from a response answers like it, switched off, and passes '
      'the editor\'s checks', () {
    final rule = mockRuleFromResponse(_response());
    expect(rule.name, 'GET /users/42');
    expect(rule.method, 'GET');
    expect(rule.statusCode, 404);
    expect(rule.headers, {
      'Content-Type': 'application/json',
      'X-Trace': 'abc',
    });
    expect(rule.body, '{\n  "id": 42\n}');
    expect(rule.enabled, isFalse);
    expect(RuleDraft.of(rule).invalid(lookupS(const Locale('en'))), isEmpty);
  });

  test('a binary body, known only as a placeholder, is left empty', () {
    expect(mockRuleFromResponse(_response(body: '<2048 bytes>')).body, '');
    expect(mockRuleFromResponse(_response(body: 'plain')).body, 'plain');
  });
}
