import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'package:devconnect_manage_tool/app.dart';
import 'package:devconnect_manage_tool/components/layout/sidebar.dart';
import 'package:devconnect_manage_tool/core/constants/ws_constants.dart';
import 'package:devconnect_manage_tool/core/providers/tab_visibility_provider.dart';
import 'package:devconnect_manage_tool/core/routes/palette/command_palette.dart';
import 'package:devconnect_manage_tool/core/routes/app_router.dart';
import 'package:devconnect_manage_tool/core/theme/theme_provider.dart';
import 'package:devconnect_manage_tool/features/all_events/presentation/detail/event_detail_panel.dart';
import 'package:devconnect_manage_tool/features/all_events/presentation/event_row/all_event_row.dart';
import 'package:devconnect_manage_tool/features/console/presentation/pages/console_page.dart';
import 'package:devconnect_manage_tool/features/console/presentation/detail/detail_panel.dart';
import 'package:devconnect_manage_tool/features/console/provider/console_providers.dart';
import 'package:devconnect_manage_tool/features/error_inspector/presentation/event_row/error_list_item.dart';
import 'package:devconnect_manage_tool/features/error_inspector/provider/error_providers.dart';
import 'package:devconnect_manage_tool/features/network_inspector/provider/network_providers.dart';
import 'package:devconnect_manage_tool/features/state_inspector/presentation/pages/state_inspector_page.dart';
import 'package:devconnect_manage_tool/features/state_inspector/provider/state_providers.dart';
import 'package:devconnect_manage_tool/models/state/state_change.dart';
import 'package:devconnect_manage_tool/models/log/error_event.dart';
import 'package:devconnect_manage_tool/models/network/network_entry.dart';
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

/// An error from `dev` at t = 5000.
class _Errors extends ErrorNotifier {
  @override
  List<ErrorEvent> build() => const [
    ErrorEvent(
      id: 'err',
      deviceId: 'dev',
      platform: ErrorPlatform.js,
      severity: ErrorSeverity.error,
      message: 'TypeError: user is undefined',
      timestamp: 5000,
    ),
  ];
}

/// Requests around the error: `dev`'s at 4000, 5000 and 6000, and another
/// device's at 5000.
class _Requests extends NetworkNotifier {
  @override
  List<NetworkEntry> build() => [
    for (final (id, device, at) in [
      ('n1', 'dev', 4000),
      ('n2', 'dev', 5000),
      ('other', 'tablet', 5000),
      ('n3', 'dev', 6000),
    ])
      NetworkEntry(
        id: id,
        deviceId: device,
        method: 'GET',
        url: 'https://api.test/$id',
        startTime: at,
        statusCode: 200,
      ),
  ];
}

/// `dev`'s Redux changes at 3000, 4500 and 7000.
class _Changes extends StateChangesNotifier {
  @override
  List<StateChange> build() => [
    for (final (id, at) in [('s1', 3000), ('s2', 4500), ('s3', 7000)])
      StateChange(
        id: id,
        deviceId: 'dev',
        stateManagerType: 'redux',
        actionName: 'action/$id',
        timestamp: at,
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

/// The whole app, [width] wide, on [start] with `dev` connected.
Future<ProviderContainer> _launch(
  WidgetTester tester, {
  double width = 1440,
  String start = '/all',
  List<Override> overrides = const [],
}) async {
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final server = _server = _Server();
  appRouter.go(start);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        wsServerProvider.overrideWithValue(server),
        consoleEntriesProvider.overrideWith(_Logs.new),
        ...overrides,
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

  testWidgets('a fold by hand is kept after a fold by itself was undone by '
      'hand', (tester) async {
    final container = await _launch(tester);
    tester.view.physicalSize = const Size(900, 900);
    await tester.pump();
    await tester.pump();
    expect(_collapsed(container), isTrue);
    container.read(sidebarCollapsedProvider.notifier).set(false);
    await tester.pump();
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

  testWidgets('on the Layout page with a capture, ⌘1 and ⌘2 frame it '
      'instead of opening pages', (tester) async {
    await _launch(tester, start: '/layout');
    await tester.tap(find.text('Capture'));
    await tester.pump();
    _server.emit(
      deviceMessage(WsMessageTypes.clientLayoutSnapshot, {
        'width': 390,
        'height': 844,
        'root': {'id': '1', 'name': 'App', 'x': 0, 'y': 0, 'w': 390, 'h': 844},
      }),
    );
    await tester.pump();
    await tester.pump();

    await _command(tester, LogicalKeyboardKey.digit1);
    await _command(tester, LogicalKeyboardKey.digit2);
    expect(appRouter.routerDelegate.currentConfiguration.uri.path, '/layout');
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
    await tester.tap(find.widgetWithText(AllEventRow, 'line 1'));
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

  testWidgets('⌘K finds a recent log; Enter opens it on the Console, '
      'selected', (tester) async {
    await _launch(tester);
    await _command(tester, LogicalKeyboardKey.keyK);
    expect(find.byType(CommandPalette), findsOneWidget);
    await tester.enterText(
      find.descendant(
        of: find.byType(CommandPalette),
        matching: find.byType(TextField),
      ),
      'line 2',
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(find.byType(CommandPalette), findsNothing);
    expect(find.byType(ConsolePage), findsOneWidget);
    expect(
      tester.widget<LogDetailPanel>(find.byType(LogDetailPanel)).entry.id,
      'e2',
    );
  });

  testWidgets('⌘K: a page found by part of its name opens with Enter', (
    tester,
  ) async {
    await _launch(tester);
    await _command(tester, LogicalKeyboardKey.keyK);
    await tester.enterText(
      find.descendant(
        of: find.byType(CommandPalette),
        matching: find.byType(TextField),
      ),
      'netw',
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(NetworkInspectorPage), findsOneWidget);
  });

  testWidgets(
    'from an error, "Network around this time" opens the device\'s request '
    'nearest at or before it',
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    (tester) async {
      // Wide enough for the Network detail in the test font.
      final container = await _launch(
        tester,
        width: 2400,
        start: '/errors',
        overrides: [
          errorEntriesProvider.overrideWith(_Errors.new),
          networkEntriesProvider.overrideWith(_Requests.new),
        ],
      );
      await tester.tap(find.byType(ErrorListItem));
      await tester.pump();
      await tester.tap(find.text('Network around this time'));
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(find.byType(NetworkInspectorPage), findsOneWidget);
      expect(container.read(selectedNetworkIdProvider), 'n2');
    },
  );

  testWidgets(
    'from an error, "State around this time" opens the Timeline on the '
    'change just before it, even from State Tools',
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    (tester) async {
      final container = await _launch(
        tester,
        width: 2400,
        start: '/state',
        overrides: [
          errorEntriesProvider.overrideWith(_Errors.new),
          stateChangesProvider.overrideWith(_Changes.new),
        ],
      );
      await tester.tap(find.text('Controls'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byTooltip('Errors'));
      await tester.pump();
      await tester.pump();
      await tester.tap(find.byType(ErrorListItem));
      await tester.pump();
      await tester.tap(find.text('State around this time'));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(find.byType(StateInspectorPage), findsOneWidget);
      expect(container.read(selectedStateChangeIdProvider), 's2');
      expect(find.text('action/s2'), findsWidgets, reason: 'on the Timeline');
    },
  );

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
