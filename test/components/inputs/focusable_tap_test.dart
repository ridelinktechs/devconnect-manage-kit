import 'package:devconnect_manage_tool/components/inputs/focusable_tap.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// The ring [key]'s tap target draws over its child, if any.
BoxBorder? _ring(WidgetTester tester, Key key) {
  final box = tester.widget<DecoratedBox>(
    find
        .descendant(of: find.byKey(key), matching: find.byType(DecoratedBox))
        .first,
  );
  return (box.decoration as BoxDecoration).border;
}

void main() {
  testWidgets('a click takes focus without a ring, and the keyboard\'s next '
      'stop draws one', (tester) async {
    const first = Key('first');
    const second = Key('second');
    await tester.pumpWidget(
      MaterialApp(
        home: Column(
          children: [
            FocusableTap(
              key: first,
              onTap: () {},
              child: const SizedBox(width: 120, height: 40),
            ),
            FocusableTap(
              key: second,
              onTap: () {},
              child: const SizedBox(width: 120, height: 40),
            ),
          ],
        ),
      ),
    );

    await tester.tap(find.byKey(first), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(_ring(tester, first), isNull);

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(_ring(tester, second), isNotNull);
    expect(_ring(tester, first), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
}
