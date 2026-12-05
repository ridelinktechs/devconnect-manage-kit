import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:devconnect_manage_tool/core/preferences/app_preferences.dart';
import 'package:devconnect_manage_tool/features/network_inspector/presentation/pages/network_inspector_page.dart';
import 'package:devconnect_manage_tool/features/network_inspector/provider/network_providers.dart';
import 'package:devconnect_manage_tool/l10n/generated/app_localizations.dart';
import 'package:devconnect_manage_tool/models/network/network_entry.dart';
import 'package:devconnect_manage_tool/server/providers/server_providers.dart';

var _next = 0;

NetworkEntry _request() {
  final n = _next++;
  return NetworkEntry(
    id: 'r$n',
    deviceId: 'd',
    method: 'GET',
    url: 'https://api.test/item/$n',
    statusCode: 200,
    startTime: 1000 + n,
    endTime: 1100 + n,
    duration: 100,
    isComplete: true,
  );
}

class _Entries extends NetworkNotifier {
  @override
  List<NetworkEntry> build() => [for (var i = 0; i < 60; i++) _request()];

  void add() => state = [...state, _request()];

  /// A limit dropping the [n] oldest as [n] more arrive.
  void roll(int n) =>
      state = [...state.skip(n), for (var i = 0; i < n; i++) _request()];
}

class _Selected extends SelectedDeviceNotifier {
  @override
  String? build() => 'd';
}

Future<(ProviderContainer, ScrollPosition, TestPointer)> _mount(
  WidgetTester tester,
) async {
  await AppPreferences().set('smoothScrollEnabled', true);
  await AppPreferences().set('smoothScrollDuration', 300);
  addTearDown(() => AppPreferences().set('smoothScrollEnabled', false));
  tester.view.physicalSize = const Size(1180, 760);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      networkEntriesProvider.overrideWith(_Entries.new),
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
        home: Scaffold(body: NetworkInspectorPage()),
      ),
    ),
  );
  for (var i = 0; i < 60; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
  final position = tester
      .stateList<ScrollableState>(find.byType(Scrollable))
      .firstWhere((s) => s.widget.axisDirection == AxisDirection.down)
      .position;
  final pointer = TestPointer(1, PointerDeviceKind.mouse);
  await tester.sendEventToBinding(
    pointer.hover(tester.getCenter(find.byType(ListView))),
  );
  return (container, position, pointer);
}

void main() {
  testWidgets('turning the wheel while requests stream scrolls the list '
      'instead of being pulled back to the newest request', (tester) async {
    final (container, position, pointer) = await _mount(tester);
    final entries = container.read(networkEntriesProvider.notifier) as _Entries;
    entries.add();
    await tester.pump(const Duration(milliseconds: 16));

    final start = position.pixels;
    final moved = <double>[];
    for (var t = 0; t < 1200; t += 8) {
      if (t % 24 == 0 && t <= 72) {
        await tester.sendEventToBinding(pointer.scroll(const Offset(0, -120)));
      }
      if (t % 96 == 0) entries.add();
      await tester.pump(const Duration(milliseconds: 8));
      moved.add(position.pixels - start);
    }

    expect(moved.last, closeTo(-4 * 120 * 2.2, 1));
    for (var i = 1; i < moved.length; i++) {
      expect(moved[i], lessThanOrEqualTo(moved[i - 1]), reason: '$moved');
    }
  });

  testWidgets('a limit dropping the oldest requests leaves the one being read '
      'where it was', (tester) async {
    final (container, position, pointer) = await _mount(tester);
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, -400)));
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final list = tester.getRect(find.byType(ListView));
    final read = find
        .textContaining('/item/', findRichText: true)
        .evaluate()
        .map((e) => (e.widget as RichText).text.toPlainText())
        .firstWhere((t) {
          final rect = tester.getRect(find.text(t, findRichText: true));
          return rect.top > list.top + 100 && rect.bottom < list.bottom;
        });
    final top = tester.getTopLeft(find.text(read, findRichText: true)).dy;

    (container.read(networkEntriesProvider.notifier) as _Entries).roll(10);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));

    expect(
      tester.getTopLeft(find.text(read, findRichText: true)).dy,
      closeTo(top, 1),
      reason: read,
    );
  });
}
