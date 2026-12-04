import 'dart:convert';

import 'package:devconnect_manage_tool/features/console/presentation/event_row/log_message_spans.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final ink = LogInk.of(
    isDark: true,
    muted: const Color(0xFF9198A1),
    error: const Color(0xFFFF6B6B),
  );

  /// The colored parts of [message]'s first line as `text=color` pairs.
  List<String> colored(String message) {
    final (spans, _) = logMessageSpans(message, ink);
    return [
      for (final span in spans.cast<TextSpan>())
        if (span.style?.color case final color?)
          '${span.text}=${switch (color) {
            _ when color == ink.key => 'key',
            _ when color == ink.string => 'string',
            _ when color == ink.number => 'number',
            _ when color == ink.type => 'type',
            _ when color == ink.error => 'error',
            _ => 'punct',
          }}',
    ];
  }

  String text(String message) =>
      logMessageSpans(message, ink).$1.map((s) => (s as TextSpan).text).join();

  test('colors a leading error name, quoted strings and numbers', () {
    const message =
        "TypeError: undefined is not a function (near '...toFixed...') at 24";
    expect(text(message), message);
    expect(colored(message), [
      'TypeError=error',
      "'...toFixed...'=string",
      '24=number',
    ]);
  });

  test('colors a leading [tag] and links, not apostrophes or words', () {
    expect(colored("[nav] can't open https://a.dev/x?id=2 for v1 user's"), [
      '[nav]=type',
      'https://a.dev/x?id=2=key',
    ]);
  });

  test('reads JSON as its summary with the type and keys colored', () {
    final object = jsonEncode({'id': 42, 'name': 'Ada', 'roles': [], 'x': 1});
    expect(text(object), 'Object {4 keys: id, name, roles, …}');
    expect(colored(object), [
      'Object=type',
      ' {=punct',
      '4=number',
      ' keys: =punct',
      'id=key',
      ', =punct',
      'name=key',
      ', =punct',
      'roles=key',
      ', =punct',
      '…=punct',
      '}=punct',
    ]);
    expect(colored('[1,2,3]'), [
      'Array=type',
      ' [=punct',
      '3=number',
      ']=punct',
    ]);
  });

  test('counts the lines after the first', () {
    expect(
      logMessageSpans('Sync finished\n  users: 120\n  took: 8 ms\n', ink).$2,
      2,
    );
    expect(logMessageSpans('one line', ink).$2, 0);
  });
}
