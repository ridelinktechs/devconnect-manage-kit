import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:devconnect_manage_tool/core/preferences/app_preferences.dart';
import 'package:devconnect_manage_tool/features/all_events/presentation/event_row/all_event_row.dart';
import 'package:devconnect_manage_tool/features/console/presentation/event_row/log_entry_content.dart';

void main() {
  test('a page keeps its picked layout for the next launch, each page its '
      'own, and a kept pick that names no layout falls back to the first', () {
    final first = ProviderContainer();
    first.read(consoleRowStyleProvider.notifier).set(2);
    first.dispose();

    final next = ProviderContainer();
    addTearDown(next.dispose);
    expect(next.read(consoleRowStyleProvider), 2);
    expect(next.read(allEventRowStyleProvider), 0);

    AppPreferences().set('allEventsRowStyle', 9);
    final later = ProviderContainer();
    addTearDown(later.dispose);
    expect(later.read(allEventRowStyleProvider), 0);
  });
}
