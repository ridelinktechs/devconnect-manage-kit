import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:devconnect_manage_tool/core/constants/ws_constants.dart';
import 'package:devconnect_manage_tool/features/network_inspector/provider/network_providers.dart';
import 'package:devconnect_manage_tool/server/providers/server_providers.dart';
import 'package:devconnect_manage_tool/server/ws_message_handler.dart';

import '../../helpers/fake_ws_server.dart';

void main() {
  test('a request turns stale on its own, with no new traffic', () async {
    final server = FakeWsServer();
    final handler = WsMessageHandler(server: server);
    final container = ProviderContainer(
      overrides: [wsMessageHandlerProvider.overrideWithValue(handler)],
    );
    addTearDown(() {
      container.dispose();
      handler.dispose();
    });
    final counts = <int>[];
    container.listen(
      staleNetworkCountProvider,
      (_, n) => counts.add(n),
      fireImmediately: true,
    );

    final almost =
        DateTime.now().millisecondsSinceEpoch -
        kStaleRequestThreshold.inMilliseconds +
        100;
    server.emit(
      deviceMessage(WsMessageTypes.clientNetworkRequestStart, {
        'requestId': 'slow',
        'url': 'https://x.dev/slow',
        'startTime': almost,
      }),
    );
    await Future<void>.delayed(Duration.zero);
    expect(counts.last, 0);

    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(counts.last, 1);
  });
}
