import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';

import 'package:devconnect_manage_tool/features/all_events/presentation/detail/state_detail.dart';
import 'package:devconnect_manage_tool/features/all_events/presentation/event_row/all_event_row.dart';
import 'package:devconnect_manage_tool/features/all_events/presentation/event_row/event_row.dart';
import 'package:devconnect_manage_tool/features/all_events/provider/all_events_provider.dart';
import 'package:devconnect_manage_tool/l10n/generated/app_localizations.dart';
import 'package:devconnect_manage_tool/models/network/network_entry.dart';
import 'package:devconnect_manage_tool/models/state/state_change.dart';
import 'package:devconnect_manage_tool/server/providers/server_providers.dart';

UnifiedEvent _request(String id, int at) => UnifiedEvent(
  type: EventType.network,
  id: id,
  deviceId: 'dev',
  timestamp: at,
  title: 'GET /v1/products',
  subtitle: '200 - 182ms',
  rawData: NetworkEntry(
    id: id,
    deviceId: 'dev',
    method: 'GET',
    url: 'https://api.shop.dev/v1/products',
    startTime: at,
    statusCode: 200,
    duration: 182,
    isComplete: true,
  ),
);

UnifiedEvent _event(EventType type, String id, int at) => UnifiedEvent(
  type: type,
  id: id,
  deviceId: 'dev',
  timestamp: at,
  title: id,
  subtitle: '',
);

/// The three requests the rows below sit among, a log and a state change.
class _Events extends AllEventsNotifier {
  @override
  List<UnifiedEvent> build() => [
    _request('a', 1000000),
    _request('b', 1002300),
    _request('c', 1002400),
    _event(EventType.log, 'ready', 1002500),
    _event(EventType.state, 'cart/add', 1002600),
  ];
}

class _AllDevices extends SelectedDeviceNotifier {
  @override
  String? build() => allDevicesValue;
}

Future<ProviderContainer> _pump(
  WidgetTester tester,
  Widget child, {
  double width = 900,
  int style = 0,
}) async {
  tester.view.physicalSize = Size(width, 400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      allEventsProvider.overrideWith(_Events.new),
      selectedDeviceProvider.overrideWith(_AllDevices.new),
    ],
  );
  addTearDown(container.dispose);
  container.read(allEventRowStyleProvider.notifier).set(style);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        home: Scaffold(body: child),
      ),
    ),
  );
  await tester.pump();
  return container;
}

Widget _row(int style) => SizedBox(
  height: allEventRowExtent(style),
  child: AllEventRow(
    event: _request('b', 1002300),
    previous: _request('a', 1000000),
    next: _request('c', 1002400),
    isSelected: false,
    platform: 'react_native',
    source: 'Shop · Pixel 9',
    onTap: () {},
    onCopyTitle: () {},
  ),
);

void main() {
  testWidgets('the timeline shows when the event came and how long after '
      'the one before', (tester) async {
    await _pump(tester, _row(0));
    expect(find.text('+2.3s'), findsOneWidget);
    expect(find.text('GET /v1/products'), findsOneWidget);
    expect(find.textContaining('200'), findsOneWidget);
    expect(find.textContaining('Shop · Pixel 9'), findsOneWidget);
    expect(find.textContaining('api.shop.dev'), findsOneWidget);
    expect(find.byTooltip('Network'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the agenda prints a minute once, on its first event, and '
      'every event\'s second', (tester) async {
    Widget line(UnifiedEvent e, [UnifiedEvent? previous]) => SizedBox(
      height: allEventRowExtent(1),
      child: AllEventRow(
        event: e,
        previous: previous,
        isSelected: false,
        platform: 'react_native',
        source: 'Shop · Pixel 9',
        onTap: () {},
        onCopyTitle: () {},
      ),
    );
    await _pump(
      tester,
      Column(
        children: [
          line(_request('a', 1000000)),
          line(_request('b', 1002300), _request('a', 1000000)),
        ],
      ),
      style: 1,
    );
    String at(String pattern, int ms) =>
        DateFormat(pattern).format(DateTime.fromMillisecondsSinceEpoch(ms));
    expect(find.text(at('HH:mm', 1000000)), findsOneWidget);
    expect(find.text(at('ss.SSS', 1000000)), findsOneWidget);
    expect(find.text(at('ss.SSS', 1002300)), findsOneWidget);
    expect(find.textContaining('api.shop.dev'), findsNWidgets(2));
    expect(find.byTooltip('Network'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the conversation puts a device\'s avatar on the first event '
      'of its run only', (tester) async {
    Widget line(UnifiedEvent e, [UnifiedEvent? previous]) => SizedBox(
      height: allEventRowExtent(3),
      child: AllEventRow(
        event: e,
        previous: previous,
        isSelected: false,
        platform: 'react_native',
        source: 'Shop · Pixel 9',
        onTap: () {},
        onCopyTitle: () {},
      ),
    );
    await _pump(
      tester,
      Column(
        children: [
          line(_request('a', 1000000)),
          line(_request('b', 1002300), _request('a', 1000000)),
        ],
      ),
      style: 3,
    );
    expect(find.byTooltip('Shop · Pixel 9'), findsOneWidget);
    expect(find.textContaining('GET /v1/products'), findsNWidgets(2));
    expect(find.byTooltip('Network'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the one-line rows stay as they were', (tester) async {
    await _pump(tester, _row(2), style: 2);
    expect(find.byType(EventRow), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (style, width) in [
    (0, 560.0),
    (1, 560.0),
    (1, 900.0),
    (3, 560.0),
    (3, 900.0),
  ]) {
    testWidgets('style $style fits a $width px list', (tester) async {
      await _pump(tester, _row(style), width: width, style: style);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a state change\'s detail names its library and colors its '
      'action, with the diff\'s size on its tab', (tester) async {
    await _pump(
      tester,
      const StateDetail(
        entry: StateChange(
          id: 's1',
          deviceId: 'dev',
          stateManagerType: 'zustand:cart',
          actionName: 'auth/login/fulfilled',
          timestamp: 1000,
          diff: [
            StateDiffEntry(path: 'a', operation: 'add', newValue: 1),
            StateDiffEntry(path: 'b', operation: 'replace', oldValue: 1),
          ],
        ),
      ),
    );
    expect(find.text('Zustand'), findsOneWidget);
    expect(find.text('cart'), findsOneWidget);
    expect(find.text('auth/login/fulfilled'), findsOneWidget);
    for (final label in ['Diff', 'Previous', 'Next', '2']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(tester.takeException(), isNull);
  });
}
