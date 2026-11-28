import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../l10n/generated/app_localizations.dart';
import '../../../../models/network/network_entry.dart';
import '../../../../models/round/mock_entry.dart';
import '../../../network_inspector/presentation/shared/detect_blob_payload.dart';

/// Ready-made rules the empty Mock Server page offers to start from.
enum RuleTemplate {
  success(LucideIcons.circleCheck, Color(0xFF10B981)),
  serverError(LucideIcons.serverCrash, Color(0xFFE5484D)),
  slow(LucideIcons.hourglass, Color(0xFFFF8A3D));

  final IconData icon;
  final Color color;

  const RuleTemplate(this.icon, this.color);

  /// The template's name on its button.
  String label(S loc) => switch (this) {
    success => loc.mockTemplateSuccess,
    serverError => loc.mockTemplateServerError,
    slow => loc.mockTemplateSlow,
  };

  /// What its button does, for screen readers.
  String newRuleLabel(S loc) => switch (this) {
    success => loc.mockNewSuccessRule,
    serverError => loc.mockNewServerErrorRule,
    slow => loc.mockNewSlowRule,
  };
}

var _sequence = 0;

/// A new enabled rule: a plain JSON answer, or [template]'s.
MockRule newMockRule(S loc, [RuleTemplate? template]) {
  final now = DateTime.now().millisecondsSinceEpoch;
  final (name, url, status, body, delayMs) = switch (template) {
    null => (loc.mockDefaultRuleName, '/api/example', 200, '{\n  "ok": true\n}', null),
    RuleTemplate.success => (
      loc.mockDefaultUsersList,
      r'/api/users$',
      200,
      '{\n  "data": [\n    { "id": 1, "name": "Ada Lovelace" }\n  ]\n}',
      null,
    ),
    RuleTemplate.serverError => (
      loc.mockTemplateServerError,
      '/api/',
      500,
      '{\n  "error": "Internal Server Error"\n}',
      null,
    ),
    RuleTemplate.slow => (
      loc.mockDefaultSlowNetwork,
      '/api/',
      200,
      '{\n  "ok": true\n}',
      3000,
    ),
  };
  return MockRule(
    id: 'r_${now}_${_sequence++}',
    name: name,
    method: 'GET',
    urlPattern: url,
    statusCode: status,
    headers: const {'Content-Type': 'application/json'},
    body: body,
    enabled: true,
    hitCount: 0,
    updatedAt: now,
    metadata: delayMs == null ? null : {'delayMs': delayMs},
  );
}

/// Headers that describe the bytes on the wire, not the body a rule sends.
const _wireHeaders = {
  'content-length',
  'content-encoding',
  'transfer-encoding',
  'connection',
};

/// The URL pattern for [url]'s request: its host and path exactly, http
/// or https, any query.
String mockPatternFor(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || !uri.hasAuthority) return '^${RegExp.escape(url)}\$';
  return '^https?://${RegExp.escape(uri.authority)}'
      '${RegExp.escape(uri.path)}(\\?.*)?\$';
}

/// A rule answering [entry]'s request the way the server did; a binary
/// body, which the desktop only has a placeholder for, is left empty. It
/// starts switched off: it matches real traffic.
MockRule mockRuleFromResponse(NetworkEntry entry) {
  final now = DateTime.now().millisecondsSinceEpoch;
  final method = entry.method.toUpperCase();
  final path = Uri.tryParse(entry.url)?.path ?? '';
  return MockRule(
    id: 'r_${now}_${_sequence++}',
    name: '$method ${path.isEmpty ? entry.url : path}',
    method: method,
    urlPattern: mockPatternFor(entry.url),
    statusCode: entry.statusCode,
    headers: {
      for (final MapEntry(:key, :value) in entry.responseHeaders.entries)
        if (!_wireHeaders.contains(key.toLowerCase())) key: value,
    },
    body: switch (entry.responseBody) {
      null => '',
      final String text when detectBlobPayload(text).$1 != null => '',
      final String text => text,
      final json => const JsonEncoder.withIndent('  ').convert(json),
    },
    enabled: false,
    hitCount: 0,
    updatedAt: now,
  );
}
