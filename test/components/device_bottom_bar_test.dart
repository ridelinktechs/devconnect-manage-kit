import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:devconnect_manage_tool/components/layout/device_bottom_bar.dart';
import 'package:devconnect_manage_tool/components/layout/unpaired_device_banner.dart';
import 'package:devconnect_manage_tool/core/providers/pairing_code_provider.dart';
import 'package:devconnect_manage_tool/l10n/generated/app_localizations.dart';
import 'package:devconnect_manage_tool/models/device_info.dart';
import 'package:devconnect_manage_tool/server/providers/server_providers.dart';

class _Devices extends ConnectedDevicesNotifier {
  _Devices(this.devices);

  final List<DeviceInfo> devices;

  @override
  List<DeviceInfo> build() => devices;
}

void main() {
  testWidgets('chips tell same-app devices apart and show their trust; a '
      'picked device stays picked; an unpaired one gets a banner', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const sim = DeviceInfo(
      deviceId: 'sim',
      deviceName: 'iPhone 16 Pro',
      platform: 'flutter',
      osVersion: 'iOS 18.2',
      appName: 'Demo',
      appVersion: '1.0.0',
      trust: 'loopback',
    );
    const phone = DeviceInfo(
      deviceId: 'phone',
      deviceName: 'Pixel 9',
      platform: 'react_native',
      osVersion: 'Android 16',
      appName: 'Demo',
      appVersion: '1.0.0',
      trust: 'none',
    );
    const iphone = DeviceInfo(
      deviceId: 'iphone',
      deviceName: 'iPhone 17',
      platform: 'ios',
      osVersion: 'iOS 27.2',
      appName: 'Demo',
      appVersion: '1.0.0',
      trust: 'none',
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          connectedDevicesProvider.overrideWith(
            () => _Devices([sim, phone, iphone]),
          ),
        ],
        child: const MaterialApp(
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          home: Scaffold(
            body: Column(
              children: [UnpairedDeviceBanner(), Spacer(), DeviceBottomBar()],
            ),
          ),
        ),
      ),
    );
    final c = ProviderScope.containerOf(
      tester.element(find.byType(DeviceBottomBar)),
    );

    expect(find.text('Flutter · iPhone 16 Pro · iOS 18.2'), findsOneWidget);
    expect(find.text('React Native · Pixel 9 · Android 16'), findsOneWidget);
    expect(find.text('Local'), findsOneWidget);
    expect(find.text('Not paired'), findsNWidgets(2));
    expect(find.textContaining('without pairing'), findsNothing);

    for (var i = 0; i < 2; i++) {
      await tester.tap(find.text('React Native · Pixel 9 · Android 16'));
      await tester.pump();
      expect(c.read(selectedDeviceProvider), 'phone');
    }
    final code = c.read(pairingCodeProvider);
    expect(
      find.textContaining("Add pairingCode: '$code' to DevConnect.init"),
      findsOneWidget,
    );

    await tester.tap(find.byTooltip('Dismiss'));
    await tester.pump();
    expect(find.textContaining('without pairing'), findsNothing);

    c.read(selectedDeviceProvider.notifier).select('iphone');
    await tester.pump();
    expect(
      find.textContaining("Add pairingCode: '$code' to DevConnect.start"),
      findsOneWidget,
    );
  });
}
