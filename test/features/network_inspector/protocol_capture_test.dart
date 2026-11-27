import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:devconnect_manage_tool/app.dart';
import 'package:devconnect_manage_tool/core/constants/ws_constants.dart';
import 'package:devconnect_manage_tool/core/routes/app_router.dart';
import 'package:devconnect_manage_tool/features/round/provider/round_providers.dart';
import 'package:devconnect_manage_tool/server/providers/server_providers.dart';

import '../../helpers/fake_ws_server.dart';

/// A server already running, so the app doesn't start a real one.
class _Server extends FakeWsServer {
  @override
  bool get isRunning => true;

  @override
  int get port => 9090;
}

void main() {
  testWidgets('protocol traffic is kept from app start, before the Network '
      'page is opened', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final server = _Server();
    appRouter.go('/all');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [wsServerProvider.overrideWithValue(server)],
        child: const DevConnectApp(),
      ),
    );
    await tester.pump();

    server
      ..emit(
        deviceMessage(WsMessageTypes.clientGraphqlOperation, {
          'operationId': 'o1',
          'operation': 'GetUser',
        }),
      )
      ..emit(
        deviceMessage(WsMessageTypes.clientWebsocketOpen, {
          'connectionId': 'c1',
          'url': 'wss://x.dev',
        }),
      )
      ..emit(
        deviceMessage(WsMessageTypes.clientGrpcCall, {
          'service': 's',
          'method': 'm',
        }),
      )
      ..emit(
        deviceMessage(WsMessageTypes.clientMockedRequest, {
          'ruleId': 'r',
          'url': 'https://x.dev/a',
        }),
      );
    await tester.pump();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(DevConnectApp)),
    );
    expect(container.read(graphqlEntriesProvider), hasLength(1));
    expect(container.read(websocketEntriesProvider), hasLength(1));
    expect(container.read(grpcEntriesProvider), hasLength(1));
    expect(container.read(mockAuditEntriesProvider), hasLength(1));
  });
}
