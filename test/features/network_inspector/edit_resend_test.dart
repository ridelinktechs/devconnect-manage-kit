import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:devconnect_manage_tool/core/constants/ws_constants.dart';
import 'package:devconnect_manage_tool/features/network_inspector/presentation/request/request_detail_panel.dart';
import 'package:devconnect_manage_tool/features/network_inspector/provider/network_providers.dart';
import 'package:devconnect_manage_tool/l10n/generated/app_localizations.dart';
import 'package:devconnect_manage_tool/server/providers/server_providers.dart';
import 'package:devconnect_manage_tool/server/ws_message_handler.dart';

import '../../helpers/fake_ws_server.dart';

void main() {
  late FakeWsServer server;
  late ProviderContainer container;

  /// The detail panel of request `r1`, after [events] arrived from `dev`.
  Future<void> open(
    WidgetTester tester,
    List<(String, Map<String, dynamic>)> events, {
    String show = 'r1',
  }) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    server = FakeWsServer();
    final handler = WsMessageHandler(server: server);
    container = ProviderContainer(
      overrides: [wsMessageHandlerProvider.overrideWithValue(handler)],
    );
    addTearDown(() {
      container.dispose();
      handler.dispose();
    });
    container.listen(networkEntriesProvider, (_, _) {});
    for (final (type, payload) in events) {
      server.emit(deviceMessage(type, payload));
    }
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) {
                container.read(selectedNetworkIdProvider);
                final entry = ref
                    .watch(networkEntriesProvider)
                    .where(
                      (e) =>
                          e.id ==
                          (ref.watch(selectedNetworkIdProvider) ?? show),
                    )
                    .firstOrNull;
                return entry == null
                    ? const SizedBox()
                    : RequestDetailPanel(
                        key: ValueKey(entry.id),
                        entry: entry,
                        onClose: () {},
                      );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  (String, Map<String, dynamic>) request(
    String id, {
    Map<String, dynamic> extra = const {},
  }) => (
    WsMessageTypes.clientNetworkRequestComplete,
    {
      'requestId': id,
      'method': 'POST',
      'url': 'https://api.x.dev/users',
      'statusCode': 201,
      'requestHeaders': {'Content-Type': 'application/json'},
      'requestBody': {'name': 'An'},
      ...extra,
    },
  );

  testWidgets('a body that isn\'t replayable disables Replay, and its start '
      'and complete merge that way', (tester) async {
    await open(tester, [
      (
        WsMessageTypes.clientNetworkRequestStart,
        {
          'requestId': 'r1',
          'url': 'https://api.x.dev/upload',
          'bodyReplayable': false,
          'bodyTruncated': true,
        },
      ),
      request('r1'),
    ]);
    final entry = container.read(networkEntriesProvider).single;
    expect((entry.bodyReplayable, entry.bodyTruncated), (false, true));
    expect(find.text('TRUNCATED'), findsOneWidget);

    await tester.tap(find.byTooltip(RegExp("^Can't replay as is")));
    await tester.pump();
    expect(server.sent, isEmpty);
  });

  testWidgets('Edit & resend sends exactly what was edited and says why the '
      'app refused it', (tester) async {
    await open(tester, [request('r1')]);
    await tester.tap(find.byTooltip('Edit & resend'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, 'URL'),
      'https://api.x.dev/users?dry=1',
    );
    await tester.tap(find.byType(DropdownButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('PUT').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add header'));
    await tester.pump();
    final names = find.widgetWithText(TextField, 'Header');
    await tester.enterText(names.last, 'X-Debug');
    await tester.enterText(find.widgetWithText(TextField, 'Value').last, '1');
    await tester.enterText(
      find
          .descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(TextField),
          )
          .last,
      '{"name":"Bo"}',
    );
    await tester.pump();
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();

    final sent = server.sent.single;
    expect(sent.type, WsMessageTypes.serverNetworkReplay);
    expect(sent.payload, {
      'requestId': 'r1',
      'method': 'PUT',
      'url': 'https://api.x.dev/users?dry=1',
      'headers': {'Content-Type': 'application/json', 'X-Debug': '1'},
      'body': '{"name":"Bo"}',
      'edited': true,
      'bodyReplayable': true,
    });

    server.emit(
      deviceMessage(WsMessageTypes.clientCommandRejected, {
        'command': WsMessageTypes.serverNetworkReplay,
        'reason': 'not_paired',
      }, correlationId: sent.id),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('The app refused it'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a replay links to the request it replays', (tester) async {
    await open(tester, [
      request('r1'),
      request('r9', extra: {'replayOf': 'r1', 'url': 'https://api.x.dev/v2'}),
    ], show: 'r9');
    await tester.tap(find.text('Replay of POST /users'));
    await tester.pump();
    expect(container.read(selectedNetworkIdProvider), 'r1');
  });
}
