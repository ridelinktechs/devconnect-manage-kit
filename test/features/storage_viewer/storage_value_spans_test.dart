import 'package:devconnect_manage_tool/features/storage_viewer/presentation/shared/storage_value_spans.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final ink = storageInkOf(isDark: true, muted: const Color(0xFF9198A1));

  /// [value]'s spans as `text=color` pairs.
  List<String> named(Object? value) => [
    for (final span in storageValueSpans(value, ink))
      if (span.text!.isNotEmpty)
        switch (span.style?.color) {
          null => span.text!,
          final c =>
            '${span.text}=${switch (c) {
              _ when c == ink.key => 'key',
              _ when c == ink.string => 'string',
              _ when c == ink.number => 'number',
              _ when c == ink.type => 'type',
              _ when c == ink.punct => 'punct',
              _ => '?',
            }}',
        },
  ];

  test('colors a scalar by its type', () {
    expect(named('dark'), ['dark=string']);
    expect(named(42), ['42=number']);
    expect(named(true), ['true=type']);
    expect(named(null), ['null=punct']);
  });

  test('reads a map as its JSON with keys, strings, numbers and literals '
      'colored', () {
    expect(
      named({'id': 42, 'name': 'Ada', 'ok': true, 'none': null, 'tags': []}),
      [
        '{=punct',
        '"id"=key',
        ':=punct',
        '42=number',
        ',=punct',
        '"name"=key',
        ':=punct',
        '"Ada"=string',
        ',=punct',
        '"ok"=key',
        ':=punct',
        'true=type',
        ',=punct',
        '"none"=key',
        ':=punct',
        'null=type',
        ',=punct',
        '"tags"=key',
        ':=punct',
        '[]}=punct',
      ],
    );
  });

  test('leaves digits and literals inside a string alone', () {
    expect(named(['a1', 2.5]), [
      '[=punct',
      '"a1"=string',
      ',=punct',
      '2.5=number',
      ']=punct',
    ]);
  });
}
