import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:devconnect_manage_tool/core/preferences/app_preferences.dart';

import 'package:devconnect_manage_tool/core/constants/ws_constants.dart';
import 'package:devconnect_manage_tool/features/network_inspector/presentation/pages/network_inspector_page.dart';
import 'package:devconnect_manage_tool/features/network_inspector/presentation/request/request_card.dart';
import 'package:devconnect_manage_tool/features/network_inspector/presentation/toolbar/segment_group.dart';
import 'package:devconnect_manage_tool/features/network_inspector/provider/network_control.dart';
import 'package:devconnect_manage_tool/features/network_inspector/provider/network_providers.dart';
import 'package:devconnect_manage_tool/features/round/presentation/mock_audit_detail.dart';
import 'package:devconnect_manage_tool/features/round/provider/round_providers.dart';
import 'package:devconnect_manage_tool/l10n/generated/app_localizations.dart';
import 'package:devconnect_manage_tool/models/round/mock_entry.dart';
import 'package:devconnect_manage_tool/server/protocol/dc_message.dart';
import 'package:devconnect_manage_tool/server/providers/server_providers.dart';
import 'package:devconnect_manage_tool/server/ws_message_handler.dart';

import '../../helpers/fake_ws_server.dart';

DCMessage _from(String device, String type, Map<String, dynamic> payload) =>
    DCMessage(
      id: '$device-$type-${payload.hashCode}',
      type: type,
      deviceId: device,
      timestamp: 0,
      payload: payload,
    );

/// One GraphQL operation, WebSocket frame, gRPC call, mocked request and
/// HTTP request from each of [devices], named after the device.
void _traffic(FakeWsServer server, List<String> devices) {
  for (final d in devices) {
    server
      ..emit(
        _from(d, WsMessageTypes.clientGraphqlOperation, {
          'operationId': 'op-$d',
          'operation': 'Get${d.toUpperCase()}',
        }),
      )
      ..emit(
        _from(d, WsMessageTypes.clientWebsocketFrame, {
          'connectionId': 'c-$d',
          'url': 'wss://$d.dev/socket',
          'payload': 'hello $d',
        }),
      )
      ..emit(
        _from(d, WsMessageTypes.clientGrpcCall, {
          'service': 'svc.$d',
          'method': 'Call',
          'status': 'OK',
        }),
      )
      ..emit(
        _from(d, WsMessageTypes.clientMockedRequest, {
          'ruleId': 'r',
          'url': 'https://$d.dev/mocked',
          'method': 'GET',
          'status': 200,
        }),
      )
      ..emit(
        _from(d, WsMessageTypes.clientNetworkRequestComplete, {
          'requestId': 'http-$d',
          'method': 'POST',
          'url': 'https://$d.dev/login',
          'statusCode': 200,
        }),
      );
  }
}

void main() {
  // Mock rules are saved in the shared preferences.
  tearDown(() => AppPreferences().set('mockRules', null));

  late FakeWsServer server;
  late WsMessageHandler handler;
  late ProviderContainer container;

  /// Inside each test body, so device messages arrive in the test's zone.
  void start() {
    server = FakeWsServer();
    handler = WsMessageHandler(server: server);
    container = ProviderContainer(
      overrides: [wsMessageHandlerProvider.overrideWithValue(handler)],
    );
    addTearDown(() {
      container.dispose();
      handler.dispose();
    });
    for (final p in [
      graphqlEntriesProvider,
      websocketEntriesProvider,
      grpcEntriesProvider,
      mockAuditEntriesProvider,
      networkEntriesProvider,
    ]) {
      container.listen(p, (_, _) {});
    }
  }

  void select(String device) =>
      container.read(selectedDeviceProvider.notifier).select(device);

  List<String> devicesIn(
    ({List<dynamic> device, List<dynamic> shown}) Function() read,
  ) => [for (final e in read().shown) e.deviceId as String];

  test('the protocol and audit lists show the picked device only', () async {
    start();
    _traffic(server, ['a', 'b']);
    await Future<void>.delayed(Duration.zero);
    final lists = [
      () => container.read(graphqlPageProvider),
      () => container.read(websocketPageProvider),
      () => container.read(grpcPageProvider),
      () => container.read(mockAuditPageProvider),
    ];

    expect(lists.map(devicesIn), everyElement(isEmpty), reason: 'none picked');
    select('a');
    expect(lists.map(devicesIn), everyElement(['a']));
    select(allDevicesValue);
    expect(lists.map(devicesIn), everyElement(['a', 'b']));
  });

  test('the search narrows what shows, not the device\'s total', () async {
    start();
    _traffic(server, ['a', 'b']);
    await Future<void>.delayed(Duration.zero);
    select(allDevicesValue);
    container.read(networkSearchProvider.notifier).set('svc.b');
    final grpc = container.read(grpcPageProvider);
    expect(grpc.shown.single.service, 'svc.b');
    expect(grpc.device, hasLength(2));
    expect(container.read(graphqlPageProvider).shown, isEmpty);
    container.read(networkSearchProvider.notifier).set('GETA');
    expect(container.read(graphqlPageProvider).shown.single.operation, 'GetA');
  });

  group('the page', () {
    Future<void> open(WidgetTester tester, {bool fresh = true}) async {
      if (fresh) start();
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      select('a');
      _traffic(server, ['a']);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            localizationsDelegates: S.localizationsDelegates,
            supportedLocales: S.supportedLocales,
            home: Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(context).copyWith(disableAnimations: true),
                child: const Scaffold(body: NetworkInspectorPage()),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    Future<void> tab(WidgetTester tester, String label) async {
      await tester.tap(find.text(label).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('a search that hides every operation offers to clear it', (
      tester,
    ) async {
      await open(tester);
      await tab(tester, 'Protocols');
      expect(find.text('GetA'), findsOneWidget);
      expect(find.byType(SegmentChip), findsNothing, reason: 'HTTP only');

      await tester.enterText(find.byType(TextField), 'nothing like it');
      await tester.pump();
      expect(find.text('Nothing matches the search'), findsOneWidget);

      await tester.tap(find.text('Clear search'));
      await tester.pump();
      expect(find.text('GetA'), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
      );
    });

    testWidgets('Clear on Protocols empties the protocol lists only', (
      tester,
    ) async {
      await open(tester);
      await tab(tester, 'Protocols');
      await tester.tap(find.byTooltip('Clear GraphQL, WebSocket and gRPC'));
      await tester.pump();
      expect(container.read(graphqlEntriesProvider), isEmpty);
      expect(container.read(websocketEntriesProvider), isEmpty);
      expect(container.read(grpcEntriesProvider), isEmpty);
      expect(container.read(mockAuditEntriesProvider), hasLength(1));
      expect(container.read(networkEntriesProvider), hasLength(1));
    });

    testWidgets('a method filter that hides every request offers to drop '
        'it', (tester) async {
      await open(tester);
      expect(find.byType(RequestCard), findsOneWidget);
      await tester.tap(find.widgetWithText(SegmentChip, 'GET'));
      await tester.pump();
      expect(find.text('No requests match'), findsOneWidget);

      await tester.tap(find.text('Show every method'));
      await tester.pump();
      expect(container.read(networkMethodFilterProvider), isNull);
      expect(find.byType(RequestCard), findsOneWidget);
    });

    testWidgets('a throttle that is on names itself on the conditions '
        'button, whose menu gives each condition its delay', (tester) async {
      await open(tester);
      container.read(networkPresetProvider.notifier).set(NetworkPreset.slow3g);
      await tester.pump();
      await tester.tap(find.text('Slow 3G'));
      await tester.pump();
      for (final text in [
        'Normal',
        'Slow',
        '+500 ms',
        '~2 s',
        'Very slow',
        '+5 s',
        'Stalled',
        '+30 s',
        'Custom…',
        '+1 s',
        'Offline',
      ]) {
        expect(find.text(text), findsOneWidget, reason: text);
      }

      await tester.tap(find.text('Normal'));
      // A menu item runs its action after the frame that closes the menu.
      await tester.pump();
      await tester.pump();
      expect(container.read(networkPresetProvider), NetworkPreset.normal);
      expect(find.text('Slow 3G'), findsNothing);
      expect(find.byTooltip('Network conditions: Normal'), findsOneWidget);
    });

    testWidgets('Custom… asks for a delay of its own, which the conditions '
        'button then shows', (tester) async {
      await open(tester);
      await tester.tap(find.byTooltip('Network conditions: Normal'));
      await tester.pump();
      await tester.tap(find.text('Custom…'));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Custom latency'), findsOneWidget);

      await tester.enterText(find.byType(TextField).last, '150000');
      await tester.pump();
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Apply'))
            .onPressed,
        isNull,
        reason: 'past the two-minute cap',
      );

      await tester.enterText(find.byType(TextField).last, '1500');
      await tester.pump();
      await tester.tap(find.text('Apply'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(container.read(networkPresetProvider), NetworkPreset.custom);
      expect(container.read(networkCustomLatencyProvider), 1500);
      expect(find.text('+1.5 s'), findsOneWidget);
      expect(
        find.byTooltip('Network conditions: Custom (+1.5 s)'),
        findsOneWidget,
      );
    });

    testWidgets('a mocked request opens with its rule, pattern, status, '
        'delay and device', (tester) async {
      start();
      container
          .read(mockRulesProvider.notifier)
          .add(
            const MockRule(
              id: 'r',
              name: 'Mocked users',
              method: 'GET',
              urlPattern: r'/mocked$',
              statusCode: 200,
              headers: {},
              body: '',
              enabled: true,
              hitCount: 0,
              updatedAt: 0,
              metadata: {'delayMs': 300},
            ),
          );
      await open(tester, fresh: false);
      await tab(tester, 'Mock Audit');
      await tester.tap(find.text('https://a.dev/mocked'));
      await tester.pump();

      final detail = find.byType(MockAuditDetail);
      Finder shows(String text) =>
          find.descendant(of: detail, matching: find.text(text));
      expect(shows('Mocked users'), findsOneWidget);
      expect(shows(r'/mocked$'), findsOneWidget);
      expect(shows('200 OK'), findsOneWidget);
      expect(shows('300 ms'), findsOneWidget);
      expect(shows('a'), findsOneWidget, reason: 'the device, by id');

      await tester.tap(find.byTooltip('Close'));
      await tester.pump();
      expect(detail, findsNothing);
    });
  });
}
