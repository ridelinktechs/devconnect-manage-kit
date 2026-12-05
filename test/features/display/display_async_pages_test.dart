import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:devconnect_manage_tool/components/viewers/json_viewer.dart';
import 'package:devconnect_manage_tool/core/preferences/app_preferences.dart';
import 'package:devconnect_manage_tool/core/theme/theme_provider.dart';
import 'package:devconnect_manage_tool/features/async_ops/presentation/pages/async_ops_page.dart';
import 'package:devconnect_manage_tool/features/display/presentation/pages/display_page.dart';
import 'package:devconnect_manage_tool/features/display/provider/display_providers.dart';
import 'package:devconnect_manage_tool/l10n/generated/app_localizations.dart';
import 'package:devconnect_manage_tool/models/device_info.dart';
import 'package:devconnect_manage_tool/models/display/display_entry.dart';
import 'package:devconnect_manage_tool/server/providers/server_providers.dart';

/// A 1×1 PNG.
const _png =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAj'
    'CB0C8AAAAASUVORK5CYII=';

DisplayEntry _shot(String id, {String device = 'a', String? image}) =>
    DisplayEntry(
      id: id,
      deviceId: device,
      name: 'shot $id',
      timestamp: 1000,
      value: {
        'user': {'name': 'Ada'},
      },
      image: image,
    );

AsyncOperationEntry _op(String id, {String? saga}) => AsyncOperationEntry(
  id: id,
  deviceId: 'a',
  operationType: AsyncOperationType.sagaCall,
  description: 'op $id',
  status: AsyncOperationStatus.resolve,
  timestamp: 1000,
  sagaName: saga,
);

class _Shots extends DisplayEntriesNotifier {
  _Shots(this.initial);
  final List<DisplayEntry> initial;

  @override
  List<DisplayEntry> build() => initial;

  void add(DisplayEntry e) => state = [...state, e];
}

class _Ops extends AsyncOpEntriesNotifier {
  _Ops(this.initial);
  final List<AsyncOperationEntry> initial;

  @override
  List<AsyncOperationEntry> build() => initial;
}

class _Devices extends ConnectedDevicesNotifier {
  @override
  List<DeviceInfo> build() => const [
    DeviceInfo(
      deviceId: 'a',
      deviceName: 'Pixel 8',
      platform: 'android',
      osVersion: '15',
      appName: 'app',
      appVersion: '1',
    ),
    DeviceInfo(
      deviceId: 'b',
      deviceName: 'iPhone 15',
      platform: 'ios',
      osVersion: '18',
      appName: 'app',
      appVersion: '1',
    ),
  ];
}

class _Selected extends SelectedDeviceNotifier {
  _Selected(this.initial);
  final String initial;

  @override
  String? build() => initial;
}

Future<ProviderContainer> _pump(
  WidgetTester tester,
  Widget page, {
  List<DisplayEntry> shots = const [],
  List<AsyncOperationEntry> ops = const [],
  String selected = 'a',
}) async {
  tester.view.physicalSize = const Size(1280, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      displayEntriesProvider.overrideWith(() => _Shots(shots)),
      asyncOperationEntriesProvider.overrideWith(() => _Ops(ops)),
      connectedDevicesProvider.overrideWith(_Devices.new),
      selectedDeviceProvider.overrideWith(() => _Selected(selected)),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        home: Scaffold(body: page),
      ),
    ),
  );
  await tester.pump();
  return container;
}

void main() {
  tearDown(() => AppPreferences().set('scrollDirection', null));

  testWidgets('Display lists the picked device\'s snapshots, names the '
      'device under All, and its search can be cleared', (tester) async {
    final container = await _pump(
      tester,
      const DisplayPage(),
      shots: [
        _shot('1'),
        _shot('2', device: 'b'),
      ],
    );
    expect(find.text('shot 1'), findsOneWidget);
    expect(find.text('shot 2'), findsNothing);
    expect(find.text('Pixel 8'), findsNothing);

    container.read(selectedDeviceProvider.notifier).select(allDevicesValue);
    await tester.pump();
    expect(find.text('shot 2'), findsOneWidget);
    expect(find.text('iPhone 15'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'nothing like it');
    await tester.pump();
    expect(find.text('No snapshots match'), findsOneWidget);
    await tester.tap(find.text('Clear search'));
    await tester.pump();
    expect(find.text('shot 1'), findsOneWidget);
  });

  testWidgets('a snapshot shows its image and its value as a tree; a '
      'broken image says so', (tester) async {
    await _pump(
      tester,
      const DisplayPage(),
      shots: [
        _shot('1', image: _png),
        _shot('2', image: '%%%'),
      ],
    );
    await tester.tap(find.text('shot 1'));
    await tester.pump();
    expect(find.byType(Image), findsOneWidget);
    expect(find.byType(JsonViewer), findsOneWidget);
    expect(find.textContaining('<image:'), findsNothing);

    await tester.tap(find.text('shot 2'));
    await tester.pump();
    expect(find.textContaining('not base64'), findsOneWidget);
  });

  testWidgets('newest first, the newest snapshot is in view as more '
      'arrive', (tester) async {
    final container = await _pump(
      tester,
      const DisplayPage(),
      shots: [for (var i = 0; i < 40; i++) _shot('$i')],
    );
    container.read(scrollDirectionProvider.notifier).set(ScrollDirection.top);
    await tester.pump();
    for (var i = 40; i < 43; i++) {
      (container.read(displayEntriesProvider.notifier) as _Shots).add(
        _shot('$i'),
      );
    }
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    final list = tester.getRect(find.byType(ListView));
    final newest = tester.getRect(find.text('shot 42'));
    expect(newest.top, greaterThanOrEqualTo(list.top));
    expect(newest.bottom, lessThanOrEqualTo(list.bottom));
  });

  testWidgets('only an operation in a saga shows a saga timeline', (
    tester,
  ) async {
    await _pump(
      tester,
      const AsyncOpsPage(),
      ops: [
        _op('1'),
        _op('2'),
        _op('3', saga: 'login'),
        _op('4', saga: 'login'),
      ],
    );
    await tester.tap(find.text('op 1'));
    await tester.pump();
    expect(find.textContaining('Saga timeline'), findsNothing);

    await tester.tap(find.text('op 3'));
    await tester.pump();
    expect(find.text('Saga timeline (2 ops)'), findsOneWidget);
  });
}
