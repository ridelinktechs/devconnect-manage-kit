import 'package:flutter/material.dart' hide FilterChip;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:devconnect_manage_tool/features/all_events/presentation/header/filter_bar.dart';
import 'package:devconnect_manage_tool/features/all_events/presentation/header/filter_chip.dart';
import 'package:devconnect_manage_tool/features/all_events/provider/all_events_provider.dart';
import 'package:devconnect_manage_tool/l10n/generated/app_localizations.dart';
import 'package:devconnect_manage_tool/server/providers/server_providers.dart';

UnifiedEvent _event(EventType type, String id, {String device = 'a'}) =>
    UnifiedEvent(
      type: type,
      id: id,
      deviceId: device,
      timestamp: 0,
      title: id,
      subtitle: '',
      level: type == EventType.network ? 'error' : 'info',
    );

/// Two logs, a failed request and a display event from device `a`, and a
/// log from device `b`.
class _Events extends AllEventsNotifier {
  @override
  List<UnifiedEvent> build() => [
    _event(EventType.log, 'l1'),
    _event(EventType.log, 'l2'),
    _event(EventType.network, 'n1'),
    _event(EventType.display, 'd1'),
    _event(EventType.log, 'l3', device: 'b'),
  ];
}

class _Selected extends SelectedDeviceNotifier {
  @override
  String? build() => 'a';
}

void main() {
  testWidgets('chips count the device\'s events whatever the filters hide, '
      'and a chip turned off stays to turn back on', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        allEventsProvider.overrideWith(_Events.new),
        selectedDeviceProvider.overrideWith(_Selected.new),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          home: const Scaffold(body: FilterBar()),
        ),
      ),
    );
    int count(String label) =>
        tester.widget<FilterChip>(find.widgetWithText(FilterChip, label)).count;

    expect(count('LOG'), 2);
    expect(count('API'), 1);
    expect(count('DISPLAY'), 1);
    expect(count('ASYNC'), 0, reason: 'shown with nothing in it');
    expect(count('ERRORS'), 1);

    final filters = container.read(allEventsFilterProvider.notifier);
    filters.toggle(EventType.log);
    filters.toggle(EventType.display);
    await tester.tap(find.widgetWithText(FilterChip, 'ERRORS'));
    await tester.pump();
    expect(count('LOG'), 2);
    expect(count('DISPLAY'), 1);
    expect(count('ERRORS'), 1);
    expect(
      tester
          .widget<FilterChip>(find.widgetWithText(FilterChip, 'DISPLAY'))
          .isActive,
      isFalse,
    );

    await tester.tap(find.widgetWithText(FilterChip, 'DISPLAY'));
    await tester.pump();
    expect(
      container.read(allEventsFilterProvider),
      contains(EventType.display),
    );
  });
}
