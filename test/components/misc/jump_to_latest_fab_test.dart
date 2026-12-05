import 'package:devconnect_manage_tool/components/misc/jump_to_latest_fab.dart';
import 'package:devconnect_manage_tool/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('waits for scroll metrics and can be placed in a Stack', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 300,
            child: Stack(
              children: [
                ListView.builder(
                  controller: controller,
                  itemExtent: 40,
                  itemCount: 20,
                  itemBuilder: (context, index) => Text('Row $index'),
                ),
                Positioned(
                  bottom: 16,
                  right: 16,
                  child: JumpToLatestFab(scrollController: controller),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);

    controller.jumpTo(40);
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text('Jump to latest'), findsOneWidget);
  });

  testWidgets(
    'one tap reaches the newest entry when the end moves on the way',
    (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      // Like the Console: entries held back while scrolled away are shown
      // once the view nears the end, which moves the end.
      var count = 20;
      late StateSetter grow;
      controller.addListener(() {
        final p = controller.position;
        if (count == 20 && p.pixels > p.maxScrollExtent - 200) {
          grow(() => count = 40);
        }
      });

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          home: Scaffold(
            body: SizedBox(
              width: 400,
              height: 300,
              child: StatefulBuilder(
                builder: (context, setState) {
                  grow = setState;
                  return Stack(
                    children: [
                      ListView.builder(
                        controller: controller,
                        itemExtent: 40,
                        itemCount: count,
                        itemBuilder: (context, index) => Text('Row $index'),
                      ),
                      PositionedJumpToLatestFab(scrollController: controller),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      await tester.tap(find.text('Jump to latest'));
      await tester.pumpAndSettle();

      expect(count, 40);
      expect(controller.position.atLatest, isTrue);
      expect(find.text('Jump to latest'), findsNothing);
    },
  );

  testWidgets(
    'positions the jump action at the horizontal center of its Stack',
    (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
          home: Scaffold(
            body: SizedBox(
              width: 400,
              height: 300,
              child: Stack(
                key: const ValueKey('fab-stack'),
                children: [
                  ListView.builder(
                    controller: controller,
                    itemExtent: 40,
                    itemCount: 20,
                    itemBuilder: (context, index) => Text('Row $index'),
                  ),
                  PositionedJumpToLatestFab(scrollController: controller),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);

      controller.jumpTo(40);
      await tester.pump();

      final stackCenter = tester.getCenter(
        find.byKey(const ValueKey('fab-stack')),
      );
      final buttonCenter = tester.getCenter(find.byType(GestureDetector));

      expect(tester.takeException(), isNull);
      expect(buttonCenter.dx, closeTo(stackCenter.dx, 0.1));
    },
  );

  testWidgets('sits on the top edge when the newest entries are on top, '
      'and slides away once the view is back on them', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 300,
            child: Stack(
              key: const ValueKey('fab-stack'),
              children: [
                ListView.builder(
                  controller: controller,
                  reverse: true,
                  itemExtent: 40,
                  itemCount: 20,
                  itemBuilder: (context, index) => Text('Row $index'),
                ),
                PositionedJumpToLatestFab(
                  scrollController: controller,
                  reversed: true,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    final stack = tester.getRect(find.byKey(const ValueKey('fab-stack')));
    final pill = tester.getRect(find.text('Jump to latest'));
    expect(pill.top - stack.top, lessThan(40));

    controller.jumpTo(controller.position.maxScrollExtent);
    await tester.pump();
    expect(find.text('Jump to latest'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Jump to latest'), findsNothing);
  });
}
