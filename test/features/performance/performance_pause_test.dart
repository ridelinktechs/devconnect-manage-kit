import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:devconnect_manage_tool/features/performance/presentation/pages/performance_page.dart';
import 'package:devconnect_manage_tool/features/performance/provider/performance_providers.dart';
import 'package:devconnect_manage_tool/l10n/generated/app_localizations.dart';
import 'package:devconnect_manage_tool/models/performance/performance_entry.dart';
import 'package:devconnect_manage_tool/server/providers/server_providers.dart';

var _seq = 0;

PerformanceEntry _fps(double value) => PerformanceEntry(
  id: 'p${_seq++}',
  deviceId: 'd',
  metricType: PerformanceMetricType.fps,
  value: value,
  timestamp: 1000 + _seq,
);

class _Samples extends PerformanceNotifier {
  @override
  List<PerformanceEntry> build() => [_fps(58)];

  void add(double fps) => state = [...state, _fps(fps)];
}

class _Selected extends SelectedDeviceNotifier {
  @override
  String? build() => 'd';
}

void main() {
  testWidgets('Stop freezes what the profiler shows while samples keep '
      'arriving, and resuming catches up', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        performanceEntriesProvider.overrideWith(_Samples.new),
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
          home: Scaffold(body: PerformancePage()),
        ),
      ),
    );
    final samples =
        container.read(performanceEntriesProvider.notifier) as _Samples;
    expect(find.text('FPS: 58'), findsOneWidget);

    await tester.tap(find.byTooltip('Stop Recording'));
    await tester.pump();
    expect(find.textContaining('Paused'), findsOneWidget);
    samples.add(31);
    await tester.pump();
    expect(find.text('FPS: 31'), findsNothing);
    expect(find.text('FPS: 58'), findsOneWidget);
    expect(container.read(latestFpsProvider), 31, reason: 'still received');

    await tester.tap(find.byTooltip('Start Recording'));
    await tester.pump();
    expect(find.textContaining('Paused'), findsNothing);
    expect(find.text('FPS: 31'), findsOneWidget);
  });
}
