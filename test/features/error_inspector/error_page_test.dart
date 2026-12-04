import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:devconnect_manage_tool/components/inputs/toggle_chip.dart';
import 'package:devconnect_manage_tool/features/error_inspector/presentation/event_row/error_list_item.dart';
import 'package:devconnect_manage_tool/features/error_inspector/presentation/pages/error_inspector_page.dart';
import 'package:devconnect_manage_tool/features/error_inspector/provider/error_providers.dart';
import 'package:devconnect_manage_tool/l10n/generated/app_localizations.dart';
import 'package:devconnect_manage_tool/models/log/error_event.dart';
import 'package:devconnect_manage_tool/server/providers/server_providers.dart';

class _Errors extends ErrorNotifier {
  @override
  List<ErrorEvent> build() => const [
    ErrorEvent(
      id: 'e1',
      deviceId: 'a',
      platform: ErrorPlatform.js,
      severity: ErrorSeverity.error,
      message: 'TypeError: x is undefined',
      timestamp: 1000,
    ),
    ErrorEvent(
      id: 'e2',
      deviceId: 'a',
      platform: ErrorPlatform.android,
      severity: ErrorSeverity.warning,
      message: 'Slow frame',
      timestamp: 2000,
    ),
  ];
}

class _Selected extends SelectedDeviceNotifier {
  @override
  String? build() => 'a';
}

Future<ProviderContainer> _open(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1440, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      errorEntriesProvider.overrideWith(_Errors.new),
      selectedDeviceProvider.overrideWith(_Selected.new),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        home: Scaffold(body: ErrorInspectorPage()),
      ),
    ),
  );
  await tester.pump();
  return container;
}

/// Rows are laid out for desktop, where icon buttons don't pad to 48 px.
final _desktop = TargetPlatformVariant.only(TargetPlatform.macOS);

void main() {
  testWidgets(
    'filters that hide every error offer to show them again, '
    'instead of "No errors recorded"',
    variant: _desktop,
    (tester) async {
      final container = await _open(tester);
      container.read(errorFilterProvider.notifier).set({ErrorPlatform.ios});
      await tester.pump();
      expect(find.text('No errors recorded'), findsNothing);
      expect(find.text('No errors match'), findsOneWidget);

      await tester.tap(find.text('Show every platform'));
      await tester.pump();
      expect(find.text('TypeError: x is undefined'), findsWidgets);
      expect(find.text('Slow frame'), findsWidgets);
    },
  );

  testWidgets('the severity menu hides a severity', variant: _desktop, (
    tester,
  ) async {
    final container = await _open(tester);
    // The pulsing error dot never settles: pump the menu's frames instead.
    await tester.tap(find.byTooltip('Severity: all'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.widgetWithText(CheckboxMenuButton, 'warning'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      container.read(errorSeverityFilterProvider),
      isNot(contains(ErrorSeverity.warning)),
    );
    expect(find.byTooltip('Severity: 4 of 5'), findsOneWidget);
    expect(find.text('Slow frame'), findsNothing);
  });

  testWidgets(
    'a severity shown again lists its errors once, in place',
    variant: _desktop,
    (tester) async {
      final container = await _open(tester);
      final slowFrames = find.text('Slow frame').evaluate().length;
      final filter = container.read(errorSeverityFilterProvider.notifier);
      filter.toggle(ErrorSeverity.error);
      await tester.pump();
      expect(find.text('TypeError: x is undefined'), findsNothing);

      filter.toggle(ErrorSeverity.error);
      await tester.pump();
      expect(find.text('TypeError: x is undefined'), findsWidgets);
      expect(find.text('Slow frame').evaluate().length, slowFrames);
    },
  );

  testWidgets(
    'a platform chip keeps its count while it hides its errors',
    variant: _desktop,
    (tester) async {
      final container = await _open(tester);
      final android = find.ancestor(
        of: find.text('Android'),
        matching: find.byType(ToggleChip),
      );
      expect(
        find.descendant(of: android, matching: find.text('1')),
        findsOneWidget,
      );

      await tester.tap(android);
      await tester.pump();
      expect(
        container.read(errorFilterProvider),
        isNot(contains(ErrorPlatform.android)),
      );
      expect(find.text('Slow frame'), findsNothing);
      expect(
        find.descendant(of: android, matching: find.text('1')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'a severity in the summary strip hides its errors and shows them again',
    variant: _desktop,
    (tester) async {
      final container = await _open(tester);
      await tester.tap(find.byTooltip('Hide Warning errors'));
      await tester.pump();
      expect(
        container.read(errorSeverityFilterProvider),
        isNot(contains(ErrorSeverity.warning)),
      );
      expect(find.text('Slow frame'), findsNothing);

      await tester.tap(find.byTooltip('Show Warning errors'));
      await tester.pump();
      expect(find.text('Slow frame'), findsWidgets);
    },
  );

  testWidgets(
    'the layout menu lays errors out as cards, tiles or one-line rows',
    variant: _desktop,
    (tester) async {
      await _open(tester);
      final item = find.ancestor(
        of: find.text('Slow frame'),
        matching: find.byType(ErrorListItem),
      );
      for (final (label, extent) in [('B', 70.0), ('C', 30.0), ('A', 76.0)]) {
        await tester.tap(find.byTooltip('Layout'));
        await tester.pump();
        await tester.tap(find.text(label));
        // A menu item runs its action after the frame that closes the menu.
        await tester.pump();
        await tester.pump();
        expect(tester.getSize(item).height, extent, reason: label);
        expect(
          find.text('TypeError: x is undefined'),
          findsWidgets,
          reason: label,
        );
        expect(tester.takeException(), isNull, reason: label);
      }
    },
  );

  testWidgets(
    'an error that arrives while the page is open is listed',
    variant: _desktop,
    (tester) async {
      final container = await _open(tester);
      container.read(errorEntriesProvider.notifier).state = [
        ...container.read(errorEntriesProvider),
        const ErrorEvent(
          id: 'e3',
          deviceId: 'a',
          platform: ErrorPlatform.js,
          severity: ErrorSeverity.error,
          message: 'ReferenceError: y is not defined',
          timestamp: 3000,
        ),
      ];
      await tester.pump();
      expect(find.text('ReferenceError: y is not defined'), findsWidgets);
    },
  );
}
