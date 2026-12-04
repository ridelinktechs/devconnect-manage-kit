import 'package:devconnect_manage_tool/features/console/presentation/event_row/log_message_spans.dart';
import 'package:devconnect_manage_tool/features/state_inspector/presentation/event_row/state_change_spans.dart';
import 'package:devconnect_manage_tool/models/state/state_change.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final ink = LogInk.of(
    isDark: true,
    muted: const Color(0xFF9198A1),
    error: const Color(0xFFFF6B6B),
  );
  const ChangeSigns signs = (
    added: Color(0xFF3FB950),
    changed: Color(0xFFFDAA5E),
    removed: Color(0xFFFF6B6B),
  );

  /// [spans] as `text=color` pairs, `text` alone when uncolored.
  List<String> named(List<TextSpan> spans) => [
    for (final span in spans)
      if (span.text!.isNotEmpty)
        switch (span.style?.color) {
          null => span.text!,
          final c =>
            '${span.text}=${switch (c) {
              _ when c == signs.added => 'added',
              _ when c == signs.changed => 'changed',
              _ when c == signs.removed => 'removed',
              _ when c == ink.key => 'key',
              _ when c == ink.string => 'string',
              _ when c == ink.number => 'number',
              _ when c == ink.type => 'type',
              _ when c == ink.punct => 'punct',
              _ => '?',
            }}',
        },
  ];

  List<String> action(String name) {
    final spans = actionSpans(name, ink, signs);
    expect(spans.map((s) => s.text).join(), name);
    return named(spans);
  }

  test('quiets the slashes and colors how an async action ended', () {
    expect(action('auth/login/fulfilled'), [
      'auth',
      '/=punct',
      'login',
      '/=punct',
      'fulfilled=added',
    ]);
    expect(action('todos/fetchTodos/rejected').last, 'rejected=removed');
    expect(action('auth/login/pending').last, 'pending=changed');
    expect(action('cart/removeItem'), ['cart', '/=punct', 'removeItem']);
  });

  test('quiets what a library puts around the name', () {
    expect(action('@action toggleTodo'), ['@action =punct', 'toggleTodo']);
    expect(action('atom:theme changed'), [
      'atom:=punct',
      'theme',
      ' changed=punct',
    ]);
    expect(action('CheckoutViewModel: applyCoupon'), [
      'CheckoutViewModel: =punct',
      'applyCoupon',
    ]);
    expect(action('SUBMIT (cart -> payment)'), [
      'SUBMIT',
      ' (cart -> payment)=punct',
    ]);
    expect(action('initial state'), ['initial state']);
  });

  test('reads a name that is all scaffolding as a type', () {
    expect(action('@@snapshot'), ['@@snapshot=type']);
    expect(action('@@redux/INIT.x1'), ['@@redux=punct', '/=punct', 'INIT.x1']);
  });

  test('knows when an action already names its store', () {
    expect(namesStore('AuthBloc changed', 'AuthBloc'), isTrue);
    expect(namesStore('query:todos updated', 'todos'), isTrue);
    expect(namesStore('cart/addItem', 'cart'), isTrue);
    expect(namesStore('addItem', 'a'), isFalse);
    expect(namesStore('SUBMIT (cart -> payment)', 'checkout'), isFalse);
    expect(namesStore('setItems', r'$items'), isFalse);
  });

  test('lists changes with their sign, path and values', () {
    final diff = [
      const StateDiffEntry(
        path: 'auth.status',
        operation: 'replace',
        oldValue: 'loading',
        newValue: 'succeeded',
      ),
      const StateDiffEntry(
        path: 'auth.user',
        operation: 'add',
        newValue: {'id': 42, 'name': 'Ada'},
      ),
      const StateDiffEntry(
        path: 'cart.total',
        operation: 'remove',
        oldValue: 49.5,
      ),
      const StateDiffEntry(path: 'flag', operation: 'replace', newValue: true),
    ];
    expect(named(changeSpans(diff, ink, signs, max: 3)), [
      '~ =changed',
      'auth.status=key',
      '  ',
      '"loading"=string',
      ' → =punct',
      '"succeeded"=string',
      '   ',
      '+ =added',
      'auth.user=key',
      '  ',
      '{2}=punct',
      '   ',
      '− =removed',
      'cart.total=key',
      '  ',
      '49.5=number',
    ]);
    expect(named(changeSpans(diff.sublist(3), ink, signs)).sublist(3), [
      'null=type',
      ' → =punct',
      'true=type',
    ]);
  });
}
