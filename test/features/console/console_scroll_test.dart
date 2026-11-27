import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:devconnect_manage_tool/core/preferences/app_preferences.dart';
import 'package:devconnect_manage_tool/core/theme/theme_provider.dart';
import 'package:devconnect_manage_tool/features/console/presentation/pages/console_page.dart';
import 'package:devconnect_manage_tool/features/console/provider/console_providers.dart';
import 'package:devconnect_manage_tool/l10n/generated/app_localizations.dart';
import 'package:devconnect_manage_tool/models/log/log_entry.dart';
import 'package:devconnect_manage_tool/server/providers/server_providers.dart';

var _next = 0;

LogEntry _log() => LogEntry(
  id: 'e${_next++}',
  deviceId: 'd',
  level: LogLevel.info,
  message: 'line $_next',
  timestamp: 1000 + _next,
);

class _Entries extends ConsoleNotifier {
  @override
  List<LogEntry> build() => [for (var i = 0; i < 60; i++) _log()];

  void add() => state = [...state, _log()];
}

class _Selected extends SelectedDeviceNotifier {
  @override
  String? build() => 'd';
}

/// Mounts the Console with 60 logs, turns the wheel four ticks away from the
/// newest log just after a log arrives, and keeps logs coming every 96 ms;
/// returns how far the list moved on each 8 ms frame.
Future<List<double>> _wheelWhileStreaming(
  WidgetTester tester, {
  required bool newestOnTop,
}) async {
  final container = await _mount(tester, newestOnTop: newestOnTop);
  final position = _position(tester);
  final pointer = TestPointer(1, PointerDeviceKind.mouse);
  await tester.sendEventToBinding(
    pointer.hover(tester.getCenter(find.byType(ConsolePage))),
  );
  final entries = container.read(consoleEntriesProvider.notifier) as _Entries;
  entries.add();
  await tester.pump(const Duration(milliseconds: 16));

  final offsets = <double>[position.pixels];
  for (var t = 0; t < 1200; t += 8) {
    if (t % 24 == 0 && t <= 72) {
      await tester.sendEventToBinding(
        pointer.scroll(Offset(0, newestOnTop ? 120 : -120)),
      );
    }
    if (t % 96 == 0) entries.add();
    await tester.pump(const Duration(milliseconds: 8));
    offsets.add(position.pixels);
  }
  return [for (final o in offsets) o - offsets.first];
}

ScrollPosition _position(WidgetTester tester) => tester
    .stateList<ScrollableState>(find.byType(Scrollable))
    .firstWhere((s) => s.position.maxScrollExtent > 1000)
    .position;

/// The Console with 60 logs, settled, newest first or last.
Future<ProviderContainer> _mount(
  WidgetTester tester, {
  required bool newestOnTop,
}) async {
  await AppPreferences().set('smoothScrollEnabled', true);
  await AppPreferences().set('smoothScrollDuration', 300);
  addTearDown(() => AppPreferences().set('smoothScrollEnabled', false));
  tester.view.physicalSize = const Size(1180, 760);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      consoleEntriesProvider.overrideWith(_Entries.new),
      selectedDeviceProvider.overrideWith(_Selected.new),
    ],
  );
  addTearDown(container.dispose);
  container
      .read(scrollDirectionProvider.notifier)
      .set(newestOnTop ? ScrollDirection.top : ScrollDirection.bottom);
  addTearDown(() => AppPreferences().set('scrollDirection', null));
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        home: Scaffold(body: ConsolePage()),
      ),
    ),
  );
  for (var i = 0; i < 60; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
  return container;
}

/// Whether the row of log [message] is on screen in the Console's list.
bool _inView(WidgetTester tester, String message) {
  final row = find.text(message);
  if (row.evaluate().isEmpty) return false;
  final list = tester.getRect(
    find.ancestor(of: row.first, matching: find.byType(Scrollable)).first,
  );
  final rect = tester.getRect(row.first);
  return rect.top >= list.top && rect.bottom <= list.bottom;
}

void main() {
  testWidgets('turning the wheel while logs stream scrolls the list instead '
      'of being pulled back to the newest log', (tester) async {
    final moved = await _wheelWhileStreaming(tester, newestOnTop: false);

    expect(moved.last, closeTo(-4 * 120 * 2.2, 1));
    for (var i = 1; i < moved.length; i++) {
      expect(moved[i], lessThanOrEqualTo(moved[i - 1]), reason: '$moved');
    }
  });

  testWidgets('with the newest log on top, a glide down keeps moving the '
      'same way and logs arriving above never move the rows', (tester) async {
    final moved = await _wheelWhileStreaming(tester, newestOnTop: true);

    expect(moved.last, closeTo(-4 * 120 * 2.2, 1));
    for (var i = 1; i < moved.length; i++) {
      expect(moved[i], lessThanOrEqualTo(moved[i - 1]), reason: '$moved');
    }
  });

  for (final newestOnTop in [true, false]) {
    testWidgets('newest ${newestOnTop ? 'first' : 'last'}: with more logs than '
        'fit, the newest log is in view, also after more arrive', (
      tester,
    ) async {
      final container = await _mount(tester, newestOnTop: newestOnTop);
      final entries =
          container.read(consoleEntriesProvider.notifier) as _Entries;
      final newest = container.read(consoleEntriesProvider).last.message;
      expect(_inView(tester, newest), isTrue, reason: newest);

      for (var i = 0; i < 3; i++) {
        entries.add();
      }
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      final logs = container.read(consoleEntriesProvider);
      expect(_inView(tester, logs.last.message), isTrue);
      expect(_inView(tester, logs.first.message), isFalse);
    });
  }
}
