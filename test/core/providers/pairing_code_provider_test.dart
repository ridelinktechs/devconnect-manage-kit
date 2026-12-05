import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:devconnect_manage_tool/core/preferences/app_preferences.dart';
import 'package:devconnect_manage_tool/core/providers/app_version_provider.dart';
import 'package:devconnect_manage_tool/core/providers/pairing_code_provider.dart';
import 'package:devconnect_manage_tool/server/providers/server_providers.dart';

void main() {
  tearDown(() => AppPreferences().set('pairingCode', null));

  test('a code is made once and kept until regenerated', () {
    final first = ProviderContainer();
    final code = first.read(pairingCodeProvider);
    first.dispose();
    expect(code, matches(RegExp(r'^[A-HJKMNP-Z2-9]{4}-[A-HJKMNP-Z2-9]{4}$')));
    expect(AppPreferences().get<String>('pairingCode'), code);

    final second = ProviderContainer();
    addTearDown(second.dispose);
    expect(second.read(pairingCodeProvider), code);
    second.read(pairingCodeProvider.notifier).regenerate();
    final fresh = second.read(pairingCodeProvider);
    expect(fresh, isNot(code));
    expect(AppPreferences().get<String>('pairingCode'), fresh);
  });

  test('the server proves the current code', () {
    final container = ProviderContainer(
      overrides: [appVersionProvider.overrideWith((_) async => '1.0.0')],
    );
    addTearDown(container.dispose);
    final server = container.read(wsServerProvider);
    expect(server.pairingCode, container.read(pairingCodeProvider));

    container.read(pairingCodeProvider.notifier).regenerate();
    expect(server.pairingCode, container.read(pairingCodeProvider));
  });
}
