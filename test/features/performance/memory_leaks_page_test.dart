import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:devconnect_manage_tool/features/performance/presentation/pages/memory_leaks_page.dart';
import 'package:devconnect_manage_tool/features/performance/provider/performance_providers.dart';
import 'package:devconnect_manage_tool/l10n/generated/app_localizations.dart';
import 'package:devconnect_manage_tool/models/performance/performance_entry.dart';
import 'package:devconnect_manage_tool/server/providers/server_providers.dart';

MemoryLeakEntry _leak(
  String id, {
  String device = 'a',
  MemoryLeakSeverity severity = MemoryLeakSeverity.warning,
}) => MemoryLeakEntry(
  id: id,
  deviceId: device,
  leakType: MemoryLeakType.undisposedController,
  objectName: 'Leak $id',
  detail: 'kept alive',
  severity: severity,
  timestamp: 1000,
);

class _Leaks extends MemoryLeakNotifier {
  @override
  List<MemoryLeakEntry> build() => [
    _leak('1'),
    _leak('2', severity: MemoryLeakSeverity.critical),
    _leak('3', device: 'b'),
  ];

  void put(MemoryLeakEntry e) => state = [...state, e];
}

class _Selected extends SelectedDeviceNotifier {
  @override
  String? build() => 'a';
}

Future<ProviderContainer> _open(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1440, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      memoryLeakEntriesProvider.overrideWith(_Leaks.new),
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
        home: Scaffold(body: MemoryLeaksPage()),
      ),
    ),
  );
  await tester.pump();
  return container;
}

/// Whether the detail panel shows leak [id] (its name is listed and shown).
bool _detailShows(String id) => find.text('Leak $id').evaluate().length > 1;

void main() {
  testWidgets('Clear and another device drop the picked leak', (tester) async {
    final container = await _open(tester);
    await tester.tap(find.text('Leak 1'));
    await tester.pump();
    expect(_detailShows('1'), isTrue);

    await tester.tap(find.byTooltip('Clear'));
    await tester.pump();
    (container.read(memoryLeakEntriesProvider.notifier) as _Leaks).put(
      _leak('1'),
    );
    await tester.pump();
    expect(find.text('Leak 1'), findsOneWidget);
    expect(_detailShows('1'), isFalse, reason: 'cleared, not back');

    await tester.tap(find.text('Leak 1'));
    await tester.pump();
    final selected = container.read(selectedDeviceProvider.notifier);
    selected.select('b');
    await tester.pump();
    selected.select('a');
    await tester.pump();
    expect(_detailShows('1'), isFalse, reason: 'dropped on the switch');
  });

  testWidgets('a severity badge shows only that severity, counted on the '
      'device whatever is hidden; the search can be cleared', (tester) async {
    await _open(tester);
    await tester.tap(find.byTooltip('Show only Critical'));
    await tester.pump();
    expect(find.text('Leak 1'), findsNothing);
    expect(find.text('Leak 2'), findsOneWidget);
    expect(find.byTooltip('Show every severity'), findsOneWidget);
    expect(find.text('1'), findsWidgets, reason: 'warning count stays');

    await tester.tap(find.byTooltip('Show every severity'));
    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pump();
    expect(find.text('No leaks match'), findsOneWidget);
    await tester.tap(find.text('Clear search'));
    await tester.pump();
    expect(find.text('Leak 1'), findsOneWidget);
    expect(find.text('Leak 2'), findsOneWidget);
  });
}
