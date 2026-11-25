import 'dart:async';

import 'package:uuid/uuid.dart';

import '../devconnect_client.dart';

/// Error message of a request aborted at a breakpoint.
const breakpointAbortMessage = 'Aborted by DevConnect breakpoint';

/// A desktop breakpoint: stops requests whose method and URL match at
/// [stage] (`request`, `response` or `both`).
class _Rule {
  _Rule(this.id, this.method, this.url, this.stage);

  final String id;
  final String method;
  final RegExp url;
  final String stage;
}

var _rules = <_Rule>[];
final _waiting = <String, Completer<Map<String, dynamic>?>>{};

/// Replaces the rules (`server:breakpoints:update`); a malformed rule is
/// skipped.
void setBreakpoints(Object? rules) {
  _rules = [
    for (final rule in rules is List ? rules : const [])
      if (rule is Map && rule['enabled'] != false)
        if (_parse(rule) case final parsed?) parsed,
  ];
}

_Rule? _parse(Map rule) {
  try {
    return _Rule(
      '${rule['id']}',
      '${rule['method'] ?? '*'}'.toUpperCase(),
      RegExp('${rule['urlPattern'] ?? ''}'),
      '${rule['stage'] ?? 'request'}',
    );
  } on FormatException {
    return null;
  }
}

/// The id of the rule that stops [method] [url] at [stage], if any.
String? breakpointFor(String stage, String method, String url) {
  for (final rule in _rules) {
    if ((rule.stage == stage || rule.stage == 'both') &&
        (rule.method == '*' || rule.method == method.toUpperCase()) &&
        rule.url.hasMatch(url)) {
      return rule.id;
    }
  }
  return null;
}

/// Sends `client:breakpoint:hit` and waits for the desktop's
/// `server:breakpoint:resume` payload. Null once
/// [DevConnectClient.breakpointTimeoutMs] pass: the request then goes on
/// unchanged, and the desktop gets `client:breakpoint:timeout`.
Future<Map<String, dynamic>?> waitAtBreakpoint({
  required String ruleId,
  required String stage,
  required String requestId,
  required Map<String, dynamic> request,
  Map<String, dynamic>? response,
}) async {
  final hitId = const Uuid().v4();
  final resumed = _waiting[hitId] = Completer();
  DevConnectClient.safeSend('client:breakpoint:hit', {
    'hitId': hitId,
    'ruleId': ruleId,
    'stage': stage,
    'requestId': requestId,
    'request': request,
    if (response != null) 'response': response,
  });
  try {
    return await resumed.future.timeout(
      Duration(milliseconds: DevConnectClient.breakpointTimeoutMs),
      onTimeout: () {
        DevConnectClient.safeSend(
            'client:breakpoint:timeout', {'hitId': hitId});
        return null;
      },
    );
  } finally {
    _waiting.remove(hitId);
  }
}

/// Lets a waiting request go on; false when none waits for that `hitId`.
bool resumeBreakpoint(Map<String, dynamic> payload) {
  final waiting = _waiting.remove(payload['hitId']);
  waiting?.complete(payload);
  return waiting != null;
}

/// The session ended: its rules go (the desktop sends them again on
/// reconnect) and waiting requests go on unchanged.
void releaseBreakpoints() {
  _rules = [];
  for (final waiting in _waiting.values) {
    waiting.complete(null);
  }
  _waiting.clear();
}
