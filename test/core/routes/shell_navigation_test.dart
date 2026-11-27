import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:devconnect_manage_tool/app.dart';
import 'package:devconnect_manage_tool/components/layout/sidebar.dart';
import 'package:devconnect_manage_tool/core/constants/ws_constants.dart';
import 'package:devconnect_manage_tool/core/providers/tab_visibility_provider.dart';
import 'package:devconnect_manage_tool/core/routes/app_router.dart';
import 'package:devconnect_manage_tool/core/theme/theme_provider.dart';
import 'package:devconnect_manage_tool/features/all_events/presentation/detail/event_detail_panel.dart';
import 'package:devconnect_manage_tool/features/all_events/presentation/event_row/event_row.dart';
import 'package:devconnect_manage_tool/features/console/presentation/pages/console_page.dart';
import 'package:devconnect_manage_tool/features/console/provider/console_providers.dart';
import 'package:devconnect_manage_tool/features/network_inspector/presentation/pages/network_inspector_page.dart';
import 'package:devconnect_manage_tool/models/log/log_entry.dart';
import 'package:devconnect_manage_tool/models/device_info.dart';
import 'package:devconnect_manage_tool/server/providers/server_providers.dart';

import '../../helpers/fake_ws_server.dart';

/// A server already running, so the app doesn't start a real one.
class _Server extends FakeWsServer {
  @override
  bool get isRunning => true;

  @override
  int get port => 9090;
}

late _Server _server;

/// Three logs from `dev`, "line 1" to "line 3".
class _Logs extends ConsoleNotifier {
  @override
  List<LogEntry> build() => [
    for (var n = 1; n <= 3; n++)
      LogEntry(
        id: 'e$n',
        deviceId: 'dev',
        level: LogLevel.info,
        message: 'line $n',
        timestamp: 1000 + n,
      ),
  ];
}

/// ⌘ on macOS, Ctrl elsewhere, held while [key] is pressed.
Future<void> _command(WidgetTester tester, LogicalKeyboardKey key) async {
  final modifier = Platform.isMacOS
      ? LogicalKeyboardKey.metaLeft
      : LogicalKeyboardKey.controlLeft;
  await tester.sendKeyDownEvent(modifier);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(modifier);
  await tester.pump();
  await tester.pump();
}

/// The whole app, [width] wide, on All with `dev` connected.
Future<ProviderContainer> _launch(
  WidgetTester tester, {
  double width = 1440,
}) async {
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final server = _server = _Server();
  appRouter.go('/all');
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        wsServerProvider.overrideWithValue(server),
        consoleEntriesProvider.overrideWith(_Logs.new),
      ],
      child: const DevConnectApp(),
    ),
  );
  final container = ProviderScope.containerOf(
    tester.element(find.byType(DevConnectApp)),
  );
  server.connect(
    const DeviceInfo(
      deviceId: 'dev',
      deviceName: 'iPhone 15',
      platform: 'react_native',
      osVersion: 'iOS 18.0',
      appName: 'okicom',
      appVersion: '1.0.0',
    ),
  );
  await tester.pump();
  await tester.pump();
  return container;
}

bool _collapsed(ProviderContainer c) => c.read(sidebarCollapsedProvider);

void main() {
  testWidgets('at the minimum width the sidebar folds once into a rail '
      'that still reaches every page, and stays open when expanded by '
      'hand', (tester) async {
    final container = await _launch(tester, width: 900);
    await tester.pump();
    expect(_collapsed(container), isTrue);

    await tester.tap(find.byTooltip(RegExp(r'^Console ')));
    await tester.pump();
    await tester.pump();
    expect(find.byType(ConsolePage), findsOneWidget);

    await tester.tap(find.byTooltip('Expand sidebar'));
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(_collapsed(container), isFalse);
    expect(find.byType(Sidebar), findsOneWidget);
    expect(find.text('Network'), findsOneWidget);
  });

  testWidgets('narrowing past the breakpoint folds the sidebar and widening '
      'unfolds it; a fold by hand is kept', (tester) async {
    final container = await _launch(tester);
    expect(_collapsed(container), isFalse);

    tester.view.physicalSize = const Size(900, 900);
    await tester.pump();
    await tester.pump();
    expect(_collapsed(container), isTrue);
    tester.view.physicalSize = const Size(1440, 900);
    await tester.pump();
    await tester.pump();
    expect(_collapsed(container), isFalse);

    container.read(sidebarCollapsedProvider.notifier).set(true);
    tester.view.physicalSize = const Size(900, 900);
    await tester.pump();
    tester.view.physicalSize = const Size(1440, 900);
    await tester.pump();
    await tester.pump();
    expect(_collapsed(container), isTrue);
  });

  testWidgets('a refusal no page shows is toasted once; the ones a page '
      'shows, and iOS finding no store, are not', (tester) async {
    await _launch(tester);
    void refuse(String command, String reason) => _server.emit(
      deviceMessage(WsMessageTypes.clientCommandRejected, {
        'command': command,
        'reason': reason,
      }),
    );

    refuse(WsMessageTypes.serverReduxDispatch, 'not_paired');
    refuse(WsMessageTypes.serverStorageRequestAll, 'no_handler');
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('refused'), findsNothing);

    refuse(WsMessageTypes.serverReload, 'not_paired');
    await tester.pump();
    await tester.pump();
    expect(find.text('iPhone 15 refused reload'), findsOneWidget);
    expect(find.textContaining('Not paired'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('⌘1-9 open the pages shown in the sidebar, in order', (
    tester,
  ) async {
    final container = await _launch(tester);
    await _command(tester, LogicalKeyboardKey.digit2);
    expect(find.byType(ConsolePage), findsOneWidget);
    expect(find.byTooltip(RegExp('^Console ')), findsOneWidget);

    container.read(tabVisibilityProvider.notifier).disable(TabKey.console);
    await tester.pump();
    await _command(tester, LogicalKeyboardKey.digit1);
    await _command(tester, LogicalKeyboardKey.digit2);
    expect(find.byType(NetworkInspectorPage), findsOneWidget);
    container.read(tabVisibilityProvider.notifier).enable(TabKey.console);
  });

  testWidgets('⌘F focuses the shown page\'s search box', (tester) async {
    await _launch(tester);
    await _command(tester, LogicalKeyboardKey.digit2);
    await _command(tester, LogicalKeyboardKey.keyF);
    final focus = FocusManager.instance.primaryFocus!;
    expect(focus.debugLabel, 'SearchField');
    expect(
      focus.context!.findAncestorWidgetOfExactType<ConsolePage>(),
      isNotNull,
    );
  });

  testWidgets('↓ moves to the next row, Enter opens it and Esc closes it', (
    tester,
  ) async {
    await _launch(tester);
    await tester.tap(find.widgetWithText(EventRow, 'line 1'));
    await tester.pump();
    expect(
      tester.widget<EventDetailPanel>(find.byType(EventDetailPanel)).event.id,
      'e1',
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(
      tester.widget<EventDetailPanel>(find.byType(EventDetailPanel)).event.id,
      'e2',
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byType(EventDetailPanel), findsNothing);
  });

  testWidgets('the Network item counts the requests a breakpoint holds', (
    tester,
  ) async {
    final container = await _launch(tester);
    Finder badge(String n) => find.descendant(
      of: find.byTooltip(RegExp(r'^Network ')),
      matching: find.text(n),
    );
    expect(badge('1'), findsNothing);

    for (final id in ['h1', 'h2']) {
      _server.emit(
        deviceMessage(WsMessageTypes.clientBreakpointHit, {
          'hitId': id,
          'request': {'method': 'GET', 'url': 'https://api.test/$id'},
        }),
      );
    }
    await tester.pump();
    await tester.pump();
    expect(badge('2'), findsOneWidget);

    container.read(sidebarCollapsedProvider.notifier).set(true);
    await tester.pump();
    expect(badge('2'), findsOneWidget, reason: 'on the rail too');
  });
}
