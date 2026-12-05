import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:devconnect_manage_tool/features/last_connected/presentation/detail/session_detail_panel.dart';
import 'package:devconnect_manage_tool/features/last_connected/presentation/pages/last_connected_page.dart';
import 'package:devconnect_manage_tool/features/last_connected/provider/history_store.dart';
import 'package:devconnect_manage_tool/features/last_connected/provider/last_connected_providers.dart';
import 'package:devconnect_manage_tool/l10n/generated/app_localizations.dart';
import 'package:devconnect_manage_tool/server/providers/server_providers.dart';

import '../../helpers/fake_ws_server.dart';
import 'sample_session.dart';

void main() {
  testWidgets('an open session stays open when another one is removed, and '
      'shows every kind of event', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          wsServerProvider.overrideWithValue(FakeWsServer()),
          historyStoreProvider.overrideWithValue(
            HistoryStore(() async => throw const FileSystemException('none')),
          ),
        ],
        child: const MaterialApp(
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          home: Scaffold(body: LastConnectedPage()),
        ),
      ),
    );
    final c = ProviderScope.containerOf(
      tester.element(find.byType(LastConnectedPage)),
    );
    final sessions = [
      for (final hour in [9, 10, 11])
        sampleSession(savedAt: DateTime(2025, 1, 2, hour)),
    ];
    for (final s in sessions) {
      c.read(lastConnectedProvider.notifier).add(s);
    }
    await tester.pump();
    String shown() => tester
        .widget<SessionDetailPanel>(find.byType(SessionDetailPanel))
        .session
        .id;

    await tester.tap(find.text('Before reload Jan 2, 10:00'));
    await tester.pump();
    expect(shown(), sessions[1].id);

    // Newest first: the 09:00 session is the last tile.
    await tester.tap(find.byTooltip('Remove from History').last);
    await tester.pump();
    expect(shown(), sessions[1].id);
    expect(find.text('boom'), findsOneWidget);
    expect(find.text('query Me'), findsOneWidget);
    expect(find.text('Native heap (MB)'), findsNothing);

    await tester.tap(find.text('Perf'));
    await tester.pump();
    expect(find.text('Native heap (MB)'), findsOneWidget);

    c.read(lastConnectedProvider.notifier).removeSession(sessions[1].id);
    await tester.pump();
    expect(find.byType(SessionDetailPanel), findsNothing);
  });
}
