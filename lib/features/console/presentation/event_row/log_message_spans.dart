import 'package:flutter/painting.dart';

import '../../../../core/utils/format/log_message_summary.dart';

/// The colors a log message's parts take in the Console list, the ones the
/// Network list paints a path with.
class LogInk {
  /// JSON keys and links.
  final Color key;

  /// Quoted strings.
  final Color string;

  /// Numbers, sizes and durations.
  final Color number;

  /// JSON types and a leading `[tag]`.
  final Color type;

  /// Brackets, commas and the like.
  final Color punct;

  /// A leading error name such as `TypeError`.
  final Color error;

  const LogInk._({
    required this.key,
    required this.string,
    required this.number,
    required this.type,
    required this.punct,
    required this.error,
  });

  factory LogInk.of({
    required bool isDark,
    required Color muted,
    required Color error,
  }) => LogInk._(
    key: isDark ? const Color(0xFF9CDCFE) : const Color(0xFF0451A5),
    string: isDark ? const Color(0xFFCE9178) : const Color(0xFFA31515),
    number: isDark ? const Color(0xFFD19A66) : const Color(0xFF986801),
    type: isDark ? const Color(0xFF4EC9B0) : const Color(0xFF267F99),
    punct: muted.withValues(alpha: 0.8),
    error: error,
  );
}

/// The longest first line the list colors; the row cuts it off long before.
const _shown = 400;

final _summary = RegExp(r'^(Object|Array) ([{\[])(.*)([}\]])(.*)$');
final _keys = RegExp(r'^(\d+) (keys?): (.*)$');
final _lead = RegExp(
  r'^(?:(\[[^\]\n]{1,40}\])|([A-Z][\w$.]*(?:Error|Exception)))',
);
final _token = RegExp(
  r'''(https?://[^\s'"`<>()\[\]]+)|((?<!\w)'[^'\n]*'(?!\w)|(?<!\w)"[^"\n]*"(?!\w)|`[^`\n]*`)|(\b\d+(?:[.,:]\d+)*(?:ms|s|KB|MB|GB|%)?\b)''',
);

/// [message]'s first line as colored spans, and how many lines follow it.
/// A JSON payload reads as its summary with the type and keys colored;
/// other text colors a leading `[tag]` or error name, links, quoted strings
/// and numbers.
(List<InlineSpan>, int) logMessageSpans(String message, LogInk ink) {
  final summary = summarizeLogMessage(message);
  final lines = summary.trim().split('\n');
  var first = lines.first;
  if (first.length > _shown) first = first.substring(0, _shown);
  final spans = summary == message
      ? _plain(first, ink, lead: true)
      : _json(first, ink);
  return (spans, lines.length - 1);
}

List<InlineSpan> _json(String line, LogInk ink) {
  final m = _summary.firstMatch(line);
  if (m == null) return _plain(line, ink);
  final punct = TextStyle(color: ink.punct);
  final keys = _keys.firstMatch(m[3]!);
  return [
    TextSpan(
      text: m[1],
      style: TextStyle(color: ink.type),
    ),
    TextSpan(text: ' ${m[2]}', style: punct),
    if (keys == null)
      ..._plain(m[3]!, ink)
    else ...[
      TextSpan(
        text: keys[1],
        style: TextStyle(color: ink.number),
      ),
      TextSpan(text: ' ${keys[2]}: ', style: punct),
      for (final (i, key) in keys[3]!.split(', ').indexed) ...[
        if (i > 0) TextSpan(text: ', ', style: punct),
        TextSpan(
          text: key,
          style: key == '…' ? punct : TextStyle(color: ink.key),
        ),
      ],
    ],
    TextSpan(text: m[4], style: punct),
    ..._plain(m[5]!, ink),
  ];
}

List<InlineSpan> _plain(String line, LogInk ink, {bool lead = false}) {
  final spans = <InlineSpan>[];
  var at = 0;
  final head = lead ? _lead.firstMatch(line) : null;
  if (head != null) {
    spans.add(
      TextSpan(
        text: head[0],
        style: head[1] != null
            ? TextStyle(color: ink.type)
            : TextStyle(color: ink.error, fontWeight: FontWeight.w700),
      ),
    );
    at = head.end;
  }
  for (final m in _token.allMatches(line, at)) {
    if (m.start > at) spans.add(TextSpan(text: line.substring(at, m.start)));
    spans.add(
      TextSpan(
        text: m[0],
        style: TextStyle(
          color: m[1] != null
              ? ink.key
              : m[2] != null
              ? ink.string
              : ink.number,
        ),
      ),
    );
    at = m.end;
  }
  if (at < line.length) spans.add(TextSpan(text: line.substring(at)));
  return spans;
}
