import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:devconnect_manage_tool/core/preferences/app_preferences.dart';
import 'package:devconnect_manage_tool/core/theme/theme_provider.dart';

void main() {
  tearDown(() => AppPreferences().set('scrollDirection', null));

  test('the auto-scroll direction is kept for the next run', () {
    final first = ProviderContainer();
    expect(first.read(scrollDirectionProvider), ScrollDirection.bottom);
    first.read(scrollDirectionProvider.notifier).set(ScrollDirection.top);
    first.dispose();
    expect(AppPreferences().get<String>('scrollDirection'), 'top');

    final second = ProviderContainer();
    addTearDown(second.dispose);
    expect(second.read(scrollDirectionProvider), ScrollDirection.top);
  });
}
