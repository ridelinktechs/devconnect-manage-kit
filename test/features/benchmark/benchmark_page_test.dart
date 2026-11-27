import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:devconnect_manage_tool/features/benchmark/presentation/pages/benchmark_page.dart';
import 'package:devconnect_manage_tool/features/benchmark/provider/benchmark_providers.dart';
import 'package:devconnect_manage_tool/l10n/generated/app_localizations.dart';
import 'package:devconnect_manage_tool/models/log/benchmark_entry.dart';
import 'package:devconnect_manage_tool/server/providers/server_providers.dart';

class _Runs extends BenchmarkNotifier {
  @override
  List<BenchmarkEntry> build() => const [
    BenchmarkEntry(
      id: 'b1',
      deviceId: 'a',
      title: 'cold start',
      startTime: 0,
      duration: 80,
    ),
  ];
}

class _Selected extends SelectedDeviceNotifier {
  @override
  String? build() => 'a';
}

void main() {
  testWidgets('a search that hides every benchmark says so and can be '
      'cleared, instead of "no benchmarks"', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        benchmarkEntriesProvider.overrideWith(_Runs.new),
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
          home: Scaffold(body: BenchmarkPage()),
        ),
      ),
    );
    expect(find.text('cold start'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'warm');
    await tester.pump();
    expect(find.text('No benchmarks match'), findsOneWidget);

    await tester.tap(find.text('Clear search'));
    await tester.pump();
    expect(find.text('cold start'), findsOneWidget);
    expect(container.read(benchmarkSearchProvider), '');
  });
}
