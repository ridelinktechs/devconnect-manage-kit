import 'package:flutter/material.dart';

import '../../../../core/theme/chrome_palette.dart';

/// Code inside guide prose: `backticked` text, and what reads as code on its
/// own: dotted names (DevConnect.start, Info.plist), calls (init()),
/// camelCase names (pairingCode), Apple NS / UI / URL names, __DEV__-style
/// flags, IPv4 addresses and localhost.
final _code = RegExp(
  r'`([^`]+)`'
  r'|\b(?:\d{1,3}\.){3}\d{1,3}(?::\d+)?\b'
  r'|\blocalhost(?::\d+)?\b'
  r'|\b__\w+__\b'
  r'|\b[A-Za-z_]\w+(?:\.[A-Za-z_]\w*)+(?:\([^()\s]*\))?'
  r'|\b[A-Za-z_]\w+\((?:[^()\s]*[:_,][^()\s]*)?\)'
  r'|\b(?:NS|UI|URL)[A-Z][A-Za-z]+\b'
  r'|\b[a-z]+[A-Z][A-Za-z0-9]*\b',
);

/// Product names written in camelCase, which stay prose.
const _names = {
  'iOS',
  'iPhone',
  'iPad',
  'iPadOS',
  'macOS',
  'watchOS',
  'tvOS',
  'visionOS',
  'gRPC',
  'cURL',
};

/// The parts of [text]: (code?, piece), in order.
List<(bool, String)> splitInlineCode(String text) {
  final parts = <(bool, String)>[];
  var at = 0;
  for (final m in _code.allMatches(text)) {
    final token = m.group(1) ?? m.group(0)!;
    if (m.group(1) == null && _names.contains(token)) continue;
    if (m.start > at) parts.add((false, text.substring(at, m.start)));
    parts.add((true, token));
    at = m.end;
  }
  if (at < text.length) parts.add((false, text.substring(at)));
  return parts;
}

/// [text] as spans for a [Text.rich] set in [style], its code in the mono
/// face on the code tint.
List<InlineSpan> inlineCodeSpans(
  BuildContext context,
  String text,
  TextStyle style,
) {
  final p = ChromePalette.of(context);
  final code = chromeMono(
    context,
    size: (style.fontSize ?? 13) - 0.5,
    color: p.isDark ? const Color(0xFFDDD6FE) : const Color(0xFF5B21B6),
  ).copyWith(backgroundColor: p.codeBg);
  return [
    for (final (isCode, piece) in splitInlineCode(text))
      TextSpan(text: piece, style: isCode ? code : null),
  ];
}
