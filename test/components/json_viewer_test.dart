import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:devconnect_manage_tool/components/misc/color_sample.dart';
import 'package:devconnect_manage_tool/components/viewers/json_viewer.dart';
import 'package:devconnect_manage_tool/core/utils/code/code_generator.dart';
import 'package:devconnect_manage_tool/l10n/generated/app_localizations.dart';

void main() {
  testWidgets('colors get a sample, look-alikes don\'t', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        home: Scaffold(
          body: JsonViewer(
            data: {
              'color': '#4F46E5',
              'border': '1px solid rgb(0, 128, 0)',
              'tier': 'gold',
              'title': 'Order #123456',
            },
          ),
        ),
      ),
    );
    final samples = tester.widgetList<ColorSample>(find.byType(ColorSample));
    expect(samples.map((s) => s.color.toARGB32()), [0xFF4F46E5, 0xFF008000]);
    expect(find.byTooltip('#4F46E5   rgba(79, 70, 229, 1)'), findsOneWidget);
  });

  testWidgets('a big list shows a page of rows at a time, building only '
      'those in view', (tester) async {
    await tester.pumpWidget(
      _app(JsonViewer(data: List.generate(450, (i) => i))),
    );
    Finder row(int i) =>
        find.textContaining(RegExp('^$i: $i\$'), findRichText: true);
    Future<void> reach(Finder target) async {
      await tester.scrollUntilVisible(
        target,
        300,
        scrollable: _downScrollable(),
      );
      await tester.pump();
    }

    final built = find.textContaining(RegExp(r'^\d+: \d+$'), findRichText: true);
    expect(built.evaluate().length, lessThan(100));

    await reach(find.text('Show 200 more (250 left)'));
    expect(row(199), findsOneWidget);
    expect(row(200), findsNothing);
    await tester.tap(find.text('Show 200 more (250 left)'));
    await tester.pump();

    await reach(find.text('Show 50 more (50 left)'));
    expect(row(399), findsOneWidget);
    await tester.tap(find.text('Show 50 more (50 left)'));
    await tester.pump();

    await reach(row(449));
    expect(find.textContaining('more ('), findsNothing);
  });

  testWidgets('a tree search opens, pages and scrolls to a match deep in '
      'a big document', (tester) async {
    await tester.pumpWidget(
      _app(
        JsonViewer(
          data: {
            'items': [
              for (var i = 0; i < 1000; i++) {'id': i, 'name': 'n$i'},
            ],
          },
        ),
      ),
    );

    await tester.enterText(find.byType(TextField), 'n777');
    await tester.pumpAndSettle();

    final match = find.textContaining('"n777"', findRichText: true);
    expect(match, findsOneWidget);
    final list = tester.getRect(_downScrollable());
    final rect = tester.getRect(match);
    expect(rect.top, greaterThanOrEqualTo(list.top));
    expect(rect.bottom, lessThanOrEqualTo(list.bottom));
  });

  testWidgets('hovering a row for its copy buttons moves no other row', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(
        JsonViewer(
          data: {for (var n = 110; n < 134; n++) 'k$n': 'w' * n, 'end': 1},
        ),
      ),
    );
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    double end() =>
        tester.getTopLeft(find.textContaining('end: 1', findRichText: true)).dy;
    final before = end();

    for (var n = 110; n < 134; n++) {
      await tester.sendEventToBinding(
        pointer.hover(
          tester.getCenter(find.textContaining('k$n:', findRichText: true)),
        ),
      );
      await tester.pump();
      expect(end(), before, reason: 'k$n');
    }
  });

  testWidgets('in a caller\'s scroll view, an expanded big tree lays out '
      'whole', (tester) async {
    await tester.pumpWidget(
      _app(
        SingleChildScrollView(
          child: JsonViewer(
            data: {
              'items': [
                for (var i = 0; i < 400; i++) {'a': i},
              ],
            },
          ),
        ),
      ),
    );

    await tester.tap(find.byTooltip('Expand all'));
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text('Show 200 more (200 left)'), findsOneWidget);
  });

  testWidgets('a long string shows its start and its length', (tester) async {
    await tester.pumpWidget(_app(JsonViewer(data: {'s': 'x' * 3000})));

    expect(
      find.textContaining(
        '3,000 characters, copy to get all',
        findRichText: true,
      ),
      findsOneWidget,
    );
    expect(find.textContaining('x' * 2001, findRichText: true), findsNothing);
  });

  testWidgets('a huge document shows whole, and its search reaches the end', (
    tester,
  ) async {
    final data = [for (var i = 0; i < 100000; i++) 'v$i', 'needle'];
    await tester.pumpWidget(_app(JsonPrettyViewer(data: data)));
    await _waitForLines(tester);
    final down = _downScrollable();

    expect(find.text('100003 lines'), findsOneWidget);
    expect(find.textContaining('of 100,003 lines'), findsNothing);

    await tester.enterText(find.byType(TextField), 'needle');
    await tester.pump();
    await tester.pump();
    expect(find.text('1/1'), findsOneWidget);
    expect(find.text('100002'), findsOneWidget);
    expect(
      tester.state<ScrollableState>(down).position.pixels,
      greaterThan(1000000),
    );

    final position = tester.state<ScrollableState>(down).position;
    position.jumpTo(position.maxScrollExtent);
    await tester.pump();
    expect(find.text('100003'), findsOneWidget);
  });

  testWidgets('without a bounded height it shows a capped start, and says so', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        SingleChildScrollView(
          child: JsonPrettyViewer(data: List.generate(100000, (i) => i)),
        ),
      ),
    );
    await _waitForLines(tester);

    expect(find.textContaining('of 100,002 lines'), findsOneWidget);
  });

  testWidgets('the JSON view finds text, marks it and scrolls to it', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        JsonPrettyViewer(
          data: {
            for (var i = 0; i < 400; i++)
              'k$i': i == 350
                  ? 'needle'
                  : i == 352
                  ? 'Needle'
                  : 'hay',
          },
        ),
      ),
    );
    await tester.runAsync(() async {
      for (
        var i = 0;
        i < 100 && find.textContaining(' lines').evaluate().isEmpty;
        i++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
      }
    });
    final down = find.byWidgetPredicate(
      (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
    );
    bool marked(Color color) =>
        tester.widgetList<RichText>(find.byType(RichText)).any((r) {
          var found = false;
          r.text.visitChildren((span) {
            found |= span.style?.backgroundColor == color;
            return !found;
          });
          return found;
        });

    await tester.enterText(find.byType(TextField), 'needle');
    await tester.pump();
    await tester.pump();

    expect(find.text('1/2'), findsOneWidget);
    expect(marked(const Color(0xFFFBBF24)), isTrue);
    expect(marked(const Color(0x59FBBF24)), isTrue);
    expect(tester.state<ScrollableState>(down).position.pixels, greaterThan(0));

    await tester.tap(find.byTooltip('Next match (↵)'));
    await tester.pump();
    expect(find.text('2/2'), findsOneWidget);
  });

  testWidgets('typing a search moves nothing in the toolbars', (tester) async {
    Future<void> settle() => tester.runAsync(() async {
      for (var i = 0; i < 40; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        await tester.pump();
      }
    });
    // Decoded, like every body the app shows.
    final data = jsonDecode(
      jsonEncode([
        for (var i = 0; i < 30; i++) {'id': i, 'name': 'item $i'},
      ]),
    );
    final views = <String, (Widget, Finder)>{
      'tree': (JsonViewer(data: data), find.byTooltip('Expand all')),
      'json': (JsonPrettyViewer(data: data), find.byTooltip('Copy JSON')),
      // Its copy buttons scroll with the code; the search bar stays put.
      'code': (
        CodeViewer(
          generated: CodeGenerator.generate(data, CodeLang.typescript),
          lang: CodeLang.typescript,
          languageLabel: 'TypeScript',
        ),
        find.byType(TextField),
      ),
    };
    for (final MapEntry(key: name, value: (view, button)) in views.entries) {
      await tester.pumpWidget(
        _app(Center(child: SizedBox(width: 420, height: 500, child: view))),
      );
      await settle();
      final field = find.byType(TextField);
      final before = (tester.getRect(field), tester.getRect(button));
      expect(before.$1.width, greaterThan(60), reason: name);

      for (final query in ['i', 'item 1', 'item 12', 'zzz']) {
        await tester.enterText(field, query);
        await tester.pump();
        expect(
          (tester.getRect(field), tester.getRect(button)),
          before,
          reason: '$name, "$query"',
        );
      }
    }

    await tester.pumpWidget(
      _app(
        Center(
          child: SizedBox(
            width: 420,
            height: 500,
            child: JsonViewer(data: data),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Table'));
    await tester.pump();
    final field = find.byType(TextField);
    final before = tester.getRect(field);
    for (final query in ['1', 'item 2']) {
      await tester.enterText(field, query);
      await tester.pump();
      expect(tester.getRect(field), before, reason: 'table, "$query"');
    }
  });

  testWidgets('the code view finds text in its types and its code', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        SingleChildScrollView(
          child: CodeViewer(
            generated: CodeGenerator.generate(
              jsonDecode('{"name": "a", "items": [{"name": "b"}]}'),
              CodeLang.typescript,
            ),
            lang: CodeLang.typescript,
            languageLabel: 'TypeScript',
          ),
        ),
      ),
    );

    await tester.enterText(find.byType(TextField), 'name');
    await tester.pump();
    final count = tester
        .widgetList<Text>(find.textContaining(RegExp(r'^1/\d+$')))
        .single
        .data!;
    final total = int.parse(count.split('/').last);
    expect(total, greaterThanOrEqualTo(4));
    expect(find.byType(TextField), findsOneWidget);

    for (var i = 2; i <= total; i++) {
      await tester.tap(find.byTooltip('Next match (↵)'));
      await tester.pump();
      expect(find.text('$i/$total'), findsOneWidget);
    }
  });

  testWidgets('long generated code shows its start, says so, and copies '
      'whole', (tester) async {
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      },
    );
    final generated = CodeGenerator.generate(
      jsonDecode(
        jsonEncode([
          for (var i = 0; i < 4000; i++) {'id': i, 'name': 'item $i'},
        ]),
      ),
      CodeLang.typescript,
    );
    final lines = '\n'.allMatches(generated.code).length + 1;
    await tester.pumpWidget(
      _app(
        CodeViewer(
          generated: generated,
          lang: CodeLang.typescript,
          languageLabel: 'TypeScript',
        ),
      ),
    );

    final shown = tester
        .widgetList<RichText>(find.byType(RichText))
        .map((t) => t.text.toPlainText())
        .reduce((a, b) => a.length > b.length ? a : b);
    expect(shown.length, lessThan(generated.code.length));
    expect(generated.code.startsWith(shown), isTrue);
    expect(find.textContaining('of ${_grouped(lines)} lines'), findsOneWidget);

    await tester.tap(find.byTooltip('Copy').last);
    await tester.pump();
    expect(copied.last, generated.code);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  testWidgets('the tree search still counts its matches', (tester) async {
    await tester.pumpWidget(
      _app(const JsonViewer(data: {'a': 'needle', 'b': 'Needle', 'c': 'x'})),
    );

    await tester.enterText(find.byType(TextField), 'needle');
    await tester.pump();

    expect(find.text('1/2'), findsOneWidget);
  });

  testWidgets('the JSON view wraps long values, and search still lands on '
      'lines after them', (tester) async {
    tester.view.physicalSize = const Size(700, 500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(
        JsonPrettyViewer(
          data: {
            'long': 'word ' * 3000,
            for (var i = 0; i < 300; i++) 'k$i': i == 250 ? 'needle' : 'hay',
          },
        ),
      ),
    );
    await _waitForLines(tester);

    expect(
      find.byWidgetPredicate(
        (w) =>
            w is SingleChildScrollView && w.scrollDirection == Axis.horizontal,
      ),
      findsNothing,
    );
    expect(
      find.textContaining('word word', findRichText: true),
      findsAtLeastNWidgets(10),
    );

    await tester.enterText(find.byType(TextField), 'needle');
    await tester.pump();
    await tester.pump();
    final number = find.text('253');
    expect(number, findsOneWidget);
    expect(tester.getTopLeft(number).dy, inInclusiveRange(0, 500));
  });

  testWidgets('the JSON view keeps one scroll length while a wrapped line '
      'scrolls past', (tester) async {
    tester.view.physicalSize = const Size(700, 500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(
        JsonPrettyViewer(
          data: {
            for (var i = 0; i < 300; i++) 'a$i': 'hay',
            'long': 'word ' * 3000,
            for (var i = 0; i < 300; i++) 'b$i': 'hay',
          },
        ),
      ),
    );
    await _waitForLines(tester);
    final position = tester.state<ScrollableState>(_downScrollable()).position;

    final lengths = <double>[];
    for (final y in [0.0, 5000.0, 9000.0, 14000.0]) {
      position.jumpTo(y);
      await tester.pump();
      lengths.add(position.maxScrollExtent);
    }
    expect(lengths.toSet(), hasLength(1));
  });

  testWidgets('deep in a huge document below a wrapped line, every line '
      'sits where it should', (tester) async {
    tester.view.physicalSize = const Size(700, 500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(
        JsonPrettyViewer(
          data: ['word ' * 400, for (var i = 0; i < 100000; i++) i],
        ),
      ),
    );
    await _waitForLines(tester);
    final viewport = _downScrollable();
    final position = tester.state<ScrollableState>(viewport).position;
    // Between 8px paddings: "[", the wrapped string, 100000 numbers and "]".
    final wrapped =
        position.maxScrollExtent +
        position.viewportDimension -
        16 -
        18 * 100002;
    expect(wrapped, greaterThan(18 * 10));

    // Line 1 is "[", line 2 the wrapped string, then number k on line k + 3.
    for (final k in [50000, 80000, 99990]) {
      position.jumpTo(8 + 18 + wrapped + k * 18);
      await tester.pump();
      expect(
        tester.getTopLeft(find.text('${k + 3}')).dy,
        closeTo(tester.getTopLeft(viewport).dy, 0.5),
      );
    }
  });

  testWidgets('the JSON view draws a wrapped line row by row, every '
      'character once and each row within the width', (tester) async {
    tester.view.physicalSize = const Size(700, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final value = [
      for (var i = 0; i < 120; i++) i.isEven ? 'w$i' : 'שלום$i',
    ].join(' ');
    await tester.pumpWidget(_app(JsonPrettyViewer(data: {'long': value})));
    await _waitForLines(tester);

    final rows = tester.widgetList<RichText>(_wrappedRows()).toList();
    expect(rows.length, greaterThan(5));
    expect(
      rows.map((r) => r.text.toPlainText()).join(),
      '  "long": ${jsonEncode(value)}',
    );
    for (final row in rows) {
      final painter = TextPainter(
        text: row.text,
        textDirection: TextDirection.ltr,
        textScaler: row.textScaler,
      )..layout(maxWidth: tester.getSize(find.byWidget(row)).width);
      expect(painter.computeLineMetrics(), hasLength(1));
      painter.dispose();
    }
  });

  testWidgets('a wrapped ASCII line breaks after spaces, a word too long '
      'for a row mid-word, every character once', (tester) async {
    tester.view.physicalSize = const Size(700, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final value =
        '${[for (var i = 0; i < 60; i++) 'word$i'].join(' ')} '
        '${'x' * 300}';
    await tester.pumpWidget(_app(JsonPrettyViewer(data: {'long': value})));
    await _waitForLines(tester);

    final rows = tester
        .widgetList<RichText>(_wrappedRows())
        .map((r) => r.text.toPlainText())
        .toList();
    expect(rows.length, greaterThan(5));
    expect(rows.join(), '  "long": ${jsonEncode(value)}');
    for (final row in rows.where((r) => r.contains('word'))) {
      expect(row, anyOf(endsWith(' '), endsWith('x')));
    }
    for (final row in tester.widgetList<RichText>(_wrappedRows())) {
      final painter = TextPainter(
        text: row.text,
        textDirection: TextDirection.ltr,
        textScaler: row.textScaler,
      )..layout(maxWidth: tester.getSize(find.byWidget(row)).width);
      expect(painter.computeLineMetrics(), hasLength(1));
      painter.dispose();
    }
  });

  testWidgets('a value cut short in the JSON view stays one string', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(700, 500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(JsonPrettyViewer(data: {'token': 'a1b2c3' * 5000})),
    );
    await _waitForLines(tester);

    final colors = <Color?>{};
    tester.widgetList<RichText>(_wrappedRows()).elementAt(1).text.visitChildren(
      (span) {
        colors.add(span.style?.color);
        return true;
      },
    );
    expect(colors, hasLength(1));
  });
}

/// The rows of the JSON view's wrapped lines, top to bottom.
Finder _wrappedRows() => find.descendant(
  of: find.byWidgetPredicate(
    (w) => w is Text && w.textSpan != null && w.softWrap == false,
  ),
  matching: find.byType(RichText),
);

/// Pumps until the JSON view has laid out its document.
Future<void> _waitForLines(WidgetTester tester) => tester.runAsync(() async {
  for (
    var i = 0;
    i < 200 && find.textContaining(' lines').evaluate().isEmpty;
    i++
  ) {
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await tester.pump();
  }
});

Finder _downScrollable() => find.byWidgetPredicate(
  (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
);

/// [n] as the en locale writes it, e.g. 12,345.
String _grouped(int n) =>
    n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');

Widget _app(Widget child) => MaterialApp(
  localizationsDelegates: S.localizationsDelegates,
  supportedLocales: S.supportedLocales,
  home: Scaffold(body: child),
);
