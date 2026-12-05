import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:devconnect_manage_tool/features/error_inspector/presentation/detail/detail_tabs.dart';
import 'package:devconnect_manage_tool/features/error_inspector/presentation/detail/error_detail_panel.dart';
import 'package:devconnect_manage_tool/l10n/generated/app_localizations.dart';
import 'package:devconnect_manage_tool/models/log/error_event.dart';

Future<ProviderContainer> _open(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1440, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer();
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        home: Scaffold(
          body: ErrorDetailPanel(
            entry: const ErrorEvent(
              id: 'e1',
              deviceId: 'a',
              platform: ErrorPlatform.js,
              severity: ErrorSeverity.error,
              message: 'TypeError: x is undefined',
              stackTrace: 'at CartRow (CartRow.tsx:24)',
              timestamp: 1000,
            ),
            onClose: () {},
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  return container;
}

void main() {
  testWidgets('the detail tabs lay out three ways, and each switches tabs', (
    tester,
  ) async {
    final container = await _open(tester);
    for (final (style, index, tab) in [
      ('B', 1, 'Stack Trace'),
      ('C', 2, 'Details'),
      ('A', 0, 'Stack Trace'),
    ]) {
      await tester.tap(find.byTooltip('Layout'));
      await tester.pump();
      await tester.tap(find.text(style));
      // A menu item runs its action after the frame that closes the menu.
      await tester.pump();
      await tester.pump();
      expect(container.read(errorDetailTabStyleProvider), index);
      expect(find.text('Message'), findsWidgets, reason: style);
      expect(tester.takeException(), isNull, reason: style);

      await tester.tap(find.text(tab).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull, reason: '$style: $tab');
      if (tab == 'Stack Trace') {
        expect(
          find.text('at CartRow (CartRow.tsx:24)'),
          findsOneWidget,
          reason: style,
        );
      } else {
        expect(find.text('js'), findsOneWidget, reason: style);
      }
    }
  });
}
