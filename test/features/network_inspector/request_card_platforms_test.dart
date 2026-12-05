import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:devconnect_manage_tool/features/network_inspector/presentation/request/request_card.dart';
import 'package:devconnect_manage_tool/l10n/generated/app_localizations.dart';
import 'package:devconnect_manage_tool/models/device_info.dart';
import 'package:devconnect_manage_tool/models/network/network_entry.dart';
import 'package:devconnect_manage_tool/server/providers/server_providers.dart';

DeviceInfo _device(String platform) => DeviceInfo(
  deviceId: platform,
  deviceName: 'Phone',
  platform: platform,
  osVersion: '1',
  appName: 'Shop',
  appVersion: '1.0',
);

/// One request of each kind a card draws differently, from [device].
List<NetworkEntry> _entries(String device, String via) => [
  NetworkEntry(
    id: '$device-ok',
    deviceId: device,
    method: 'GET',
    url: 'https://api.shop.dev/v1/users/8f14e45f/orders?status=open&limit=20',
    statusCode: 200,
    startTime: 0,
    duration: 120,
    isComplete: true,
    via: via,
  ),
  NetworkEntry(
    id: '$device-404',
    deviceId: device,
    method: 'POST',
    url: 'https://api.shop.dev/v1/cart/items/17',
    statusCode: 404,
    startTime: 0,
    duration: 3,
    isComplete: true,
    via: via,
    source: 'library',
    serviceName: 'Firebase',
  ),
  NetworkEntry(
    id: '$device-500',
    deviceId: device,
    method: 'DELETE',
    url: 'https://api.shop.dev/v1/orders/42',
    statusCode: 500,
    startTime: 0,
    duration: 1800,
    isComplete: true,
    via: via,
  ),
  NetworkEntry(
    id: '$device-failed',
    deviceId: device,
    method: 'PATCH',
    url: 'https://api.shop.dev/v1/analytics/events',
    startTime: 0,
    duration: 2,
    isComplete: true,
    error: 'Connection refused',
    via: via,
  ),
  NetworkEntry(
    id: '$device-pending',
    deviceId: device,
    method: 'OPTIONS',
    url: 'https://api.shop.dev/v1/recommendations?ms=120000',
    startTime: 0,
    via: via,
  ),
];

void main() {
  // What the grey label shows: how React Native sent the request, else the
  // platform, since only that SDK reports fetch or xhr.
  const platforms = {
    'react_native': 'fetch',
    'flutter': 'Flutter',
    'android': 'Android',
    'ios': 'iOS',
  };

  for (final MapEntry(key: platform, value: label) in platforms.entries) {
    testWidgets('requests from $platform lay out in every style and width', (
      tester,
    ) async {
      final via = platform == 'react_native' ? 'fetch' : 'unknown';
      for (final style in [0, 1, 2]) {
        for (final width in [1000.0, 380.0]) {
          final container = ProviderContainer(
            overrides: [
              connectedDevicesProvider.overrideWithBuild(
                (_, _) => [_device(platform)],
              ),
            ],
          );
          container.read(requestCardStyleProvider.notifier).set(style);
          container
              .read(selectedDeviceProvider.notifier)
              .select(allDevicesValue);
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                localizationsDelegates: S.localizationsDelegates,
                supportedLocales: S.supportedLocales,
                theme: ThemeData.dark(),
                home: Scaffold(
                  body: Center(
                    child: SizedBox(
                      width: width,
                      child: ListView(
                        children: [
                          for (final e in _entries(platform, via))
                            RequestCard(
                              entry: e,
                              isSelected: false,
                              onTap: () {},
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          expect(
            tester.takeException(),
            isNull,
            reason: '$platform, style $style, ${width}px',
          );
          expect(find.byType(RequestCard), findsNWidgets(5));
          if (width > 400) {
            expect(find.text(label), findsWidgets, reason: platform);
          }
          await tester.pumpWidget(const SizedBox());
          container.dispose();
        }
      }
    });
  }
}
