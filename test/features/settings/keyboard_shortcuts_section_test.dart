import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:devconnect_manage_tool/features/settings/presentation/sections/keyboard_shortcuts_section.dart';
import 'package:devconnect_manage_tool/features/settings/presentation/tips/keycap.dart';
import 'package:devconnect_manage_tool/l10n/generated/app_localizations.dart';

void main() {
  testWidgets('Guides lists every shortcut with its keys', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        home: Scaffold(
          body: SingleChildScrollView(child: KeyboardShortcutsSection()),
        ),
      ),
    );
    for (final line in [
      'Open the command palette: pages, actions and recent events',
      'Go to the 1st–9th page in the sidebar',
      "Focus the page's search box",
      'Close the detail panel',
    ]) {
      expect(find.text(line), findsOneWidget, reason: line);
    }
    expect(find.widgetWithText(Keycap, 'K'), findsOneWidget);
    expect(find.widgetWithText(Keycap, 'Esc'), findsOneWidget);
  });
}
