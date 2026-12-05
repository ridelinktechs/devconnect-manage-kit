import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:devconnect_manage_tool/server/providers/server_providers.dart';

void main() {
  test('"All devices" leaves out the hidden ones, a picked device shows '
      'even when hidden, and only "All" names where events came from', () {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    bool shows(String id) => c.read(shownDeviceProvider)(id);

    expect(shows('a'), isFalse, reason: 'nothing picked yet');

    c.read(selectedDeviceProvider.notifier).select(allDevicesValue);
    expect([shows('a'), shows('b')], [true, true]);
    expect(c.read(namesSourceProvider), isTrue);

    c.read(hiddenDevicesProvider.notifier).toggle('a');
    expect([shows('a'), shows('b')], [false, true]);

    c.read(selectedDeviceProvider.notifier).select('a');
    expect([shows('a'), shows('b')], [true, false]);
    expect(c.read(namesSourceProvider), isFalse);

    c.read(hiddenDevicesProvider.notifier).toggle('a');
    expect(c.read(hiddenDevicesProvider), isEmpty);
  });
}
