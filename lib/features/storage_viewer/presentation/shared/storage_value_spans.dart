import 'dart:convert';

import 'package:flutter/painting.dart';

/// The colors a stored value's parts take in the key-value table, the ones
/// the Console's messages use.
typedef StorageInk = ({
  Color key,
  Color string,
  Color number,
  Color type,
  Color punct,
});

StorageInk storageInkOf({required bool isDark, required Color muted}) => (
  key: isDark ? const Color(0xFF9CDCFE) : const Color(0xFF0451A5),
  string: isDark ? const Color(0xFFCE9178) : const Color(0xFFA31515),
  number: isDark ? const Color(0xFFD19A66) : const Color(0xFF986801),
  type: isDark ? const Color(0xFF4EC9B0) : const Color(0xFF267F99),
  punct: muted.withValues(alpha: 0.8),
);

final _token = RegExp(
  r'("(?:\\.|[^"\\])*")(\s*:)?|(-?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?)|\b(true|false|null)\b',
);

/// [value] as spans colored by its type: a string in the string color, a
/// number in the number color, true in the type color, null muted, and a
/// map or list as its JSON with its keys in the key color.
List<TextSpan> storageValueSpans(Object? value, StorageInk ink) {
  if (value is String) {
    return [
      TextSpan(
        text: value,
        style: TextStyle(color: ink.string),
      ),
    ];
  }
  if (value is num) {
    return [
      TextSpan(
        text: '$value',
        style: TextStyle(color: ink.number),
      ),
    ];
  }
  if (value is bool) {
    return [
      TextSpan(
        text: '$value',
        style: TextStyle(color: ink.type),
      ),
    ];
  }
  if (value == null) {
    return [
      TextSpan(
        text: 'null',
        style: TextStyle(color: ink.punct),
      ),
    ];
  }
  final String json;
  try {
    json = jsonEncode(value);
  } catch (_) {
    return [
      TextSpan(
        text: '$value',
        style: TextStyle(color: ink.punct),
      ),
    ];
  }
  final spans = <TextSpan>[];
  var at = 0;
  for (final m in _token.allMatches(json)) {
    if (m.start > at) {
      spans.add(
        TextSpan(
          text: json.substring(at, m.start),
          style: TextStyle(color: ink.punct),
        ),
      );
    }
    if (m.group(1) case final string?) {
      spans.add(
        TextSpan(
          text: string,
          style: TextStyle(color: m.group(2) != null ? ink.key : ink.string),
        ),
      );
      if (m.group(2) case final colon?) {
        spans.add(
          TextSpan(
            text: colon,
            style: TextStyle(color: ink.punct),
          ),
        );
      }
    } else {
      spans.add(
        TextSpan(
          text: m.group(0),
          style: TextStyle(color: m.group(3) != null ? ink.number : ink.type),
        ),
      );
    }
    at = m.end;
  }
  if (at < json.length) {
    spans.add(
      TextSpan(
        text: json.substring(at),
        style: TextStyle(color: ink.punct),
      ),
    );
  }
  return spans;
}
