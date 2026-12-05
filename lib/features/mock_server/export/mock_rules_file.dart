import 'dart:convert';

import '../../../l10n/generated/app_localizations.dart';
import '../../../models/round/mock_entry.dart';
import '../presentation/editor/rule_draft.dart';

/// [rules] as the `.json` file Export saves and Import reads.
String encodeMockRules(List<MockRule> rules) =>
    const JsonEncoder.withIndent('  ').convert({
      'format': 'devconnect-mock-rules',
      'version': 1,
      'rules': [for (final r in rules) r.toJson()],
    });

/// The rules in [text]: an export, or a bare list of rules. Each must
/// pass the editor's checks; a [FormatException] says which doesn't.
List<MockRule> decodeMockRules(S loc, String text) {
  final decoded = jsonDecode(text);
  final list = decoded is Map ? decoded['rules'] : decoded;
  if (list is! List) {
    throw FormatException(loc.mockImportNoList);
  }
  final rules = [for (final (i, item) in list.indexed) _rule(loc, item, i + 1)];
  final ids = <String>{};
  for (final r in rules) {
    if (!ids.add(r.id)) {
      throw FormatException(loc.mockImportDuplicateId(r.id));
    }
  }
  return rules;
}

MockRule _rule(S loc, Object? item, int n) {
  if (item is! Map || item['id'] is! String || '${item['id']}'.isEmpty) {
    throw FormatException(loc.mockImportNoId(n));
  }
  final MockRule rule;
  try {
    rule = MockRule.fromJson(item.cast<String, dynamic>());
  } catch (_) {
    throw FormatException(loc.mockImportWrongType(n));
  }
  final draft = RuleDraft.of(rule);
  for (final field in draft.invalid(loc)) {
    throw FormatException(
      loc.mockImportBadRule(
        n,
        rule.name.isEmpty ? rule.id : rule.name,
        '${draft.errorOf(loc, field)}',
      ),
    );
  }
  return rule;
}

/// [current] with [imported] merged in: a rule with an imported one's id
/// is replaced where it is, the others are added at the end.
List<MockRule> mergeMockRules(List<MockRule> current, List<MockRule> imported) {
  final byId = {for (final r in imported) r.id: r};
  return [for (final r in current) byId.remove(r.id) ?? r, ...byId.values];
}
