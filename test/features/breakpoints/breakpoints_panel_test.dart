import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:devconnect_manage_tool/core/constants/ws_constants.dart';
import 'package:devconnect_manage_tool/core/preferences/app_preferences.dart';
import 'package:devconnect_manage_tool/features/breakpoints/presentation/breakpoints_panel.dart';
import 'package:devconnect_manage_tool/features/breakpoints/provider/breakpoint_providers.dart';
import 'package:devconnect_manage_tool/features/mock_server/presentation/editor/body_field.dart';
import 'package:devconnect_manage_tool/l10n/generated/app_localizations.dart';
import 'package:devconnect_manage_tool/models/device_info.dart';
import 'package:devconnect_manage_tool/server/providers/server_providers.dart';
import 'package:devconnect_manage_tool/server/ws_message_handler.dart';

import '../../helpers/fake_ws_server.dart';

const _pixel = DeviceInfo(
  deviceId: 'dev',
  deviceName: 'Pixel 8',
  platform: 'flutter',
  osVersion: '15',
  appName: 'app',
  appVersion: '1.0.0',
  trust: 'loopback',
  capabilities: ['breakpoints'],
);

void main() {
  tearDown(() => AppPreferences().set('breakpointRules', null));

  Future<(FakeWsServer, ProviderContainer)> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1300, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final server = FakeWsServer();
    final handler = WsMessageHandler(server: server);
    final container = ProviderContainer(
      overrides: [wsMessageHandlerProvider.overrideWithValue(handler)],
    );
    addTearDown(() {
      container.dispose();
      handler.dispose();
    });
    container.listen(breakpointSyncProvider, (_, _) {});
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          home: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: const Scaffold(body: BreakpointsPanel()),
            ),
          ),
        ),
      ),
    );
    server.connect(_pixel);
    await tester.pump();
    await tester.pump();
    return (server, container);
  }

  void hit(FakeWsServer server, {String stage = 'request'}) => server.emit(
    deviceMessage(WsMessageTypes.clientBreakpointHit, {
      'hitId': 'h1',
      'ruleId': 'b1',
      'stage': stage,
      'requestId': 'r1',
      'request': {
        'method': 'POST',
        'url': 'https://api.x.dev/login',
        'headers': {'Content-Type': 'application/json'},
        'body': '{"user":"an"}',
      },
      if (stage == 'response')
        'response': {
          'status': 200,
          'headers': {'Content-Type': 'application/json'},
          'body': '<512 bytes>',
        },
    }),
  );

  testWidgets('a half-typed pattern stays on the desktop; a valid one goes '
      'to the device on Enter', (tester) async {
    final (server, container) = await open(tester);
    await tester.tap(find.text('Add rule'));
    await tester.pump();
    final pattern = find.byType(TextField).first;
    expect(find.text('Enter a pattern; .* matches every URL'), findsOneWidget);

    await tester.enterText(pattern, '/users/(');
    await tester.pump();
    expect(find.textContaining('Not a valid regex'), findsOneWidget);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(container.read(breakpointRulesProvider).single.urlPattern, '');

    await tester.enterText(pattern, r'/users/\d+');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    final pushed = server.sent.last;
    expect(pushed.type, WsMessageTypes.serverBreakpointsUpdate);
    expect(
      (pushed.payload['rules'] as List).single['urlPattern'],
      r'/users/\d+',
    );
    await letCommandsTimeOut(tester);
  });

  testWidgets('a paused request is edited and let go with only what changed', (
    tester,
  ) async {
    final (server, container) = await open(tester);
    hit(server);
    await tester.pump();
    await tester.pump();
    expect(find.text('Paused before it is sent'), findsOneWidget);
    expect(find.textContaining('goes on by itself in'), findsWidgets);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
      reason: 'nothing edited yet',
    );

    await tester.enterText(
      find.descendant(
        of: find.byType(BodyField),
        matching: find.byType(TextField),
      ),
      '{"user":"bo"}',
    );
    await tester.pump();
    await tester.tap(find.text('Continue with edits'));
    await tester.pump();

    expect(server.sent.last.type, WsMessageTypes.serverBreakpointResume);
    expect(server.sent.last.payload, {
      'hitId': 'h1',
      'action': 'continue',
      'request': {'body': '{"user":"bo"}'},
    });
    expect(container.read(breakpointHitsProvider), isEmpty);
    expect(find.text('Nothing paused'), findsOneWidget);
    await letCommandsTimeOut(tester);
    await letCommandsTimeOut(tester);
  });

  testWidgets('a paused request is let go with only a header edited', (
    tester,
  ) async {
    final (server, _) = await open(tester);
    hit(server);
    await tester.pump();
    await tester.pump();

    await tester.enterText(find.text('application/json'), 'text/plain');
    await tester.pump();
    await tester.tap(find.text('Continue with edits'));
    await tester.pump();

    expect(server.sent.last.type, WsMessageTypes.serverBreakpointResume);
    expect(server.sent.last.payload, {
      'hitId': 'h1',
      'action': 'continue',
      'request': {
        'headers': {'Content-Type': 'text/plain'},
      },
    });
    await letCommandsTimeOut(tester);
    await letCommandsTimeOut(tester);
  });

  testWidgets('a response with a binary body can be aborted, its body left '
      'alone', (tester) async {
    final (server, _) = await open(tester);
    hit(server, stage: 'response');
    await tester.pump();
    await tester.pump();
    expect(find.text('Paused with its response'), findsOneWidget);
    expect(find.textContaining('Binary body'), findsOneWidget);
    expect(find.byType(BodyField), findsNothing);

    await tester.tap(find.text('Abort'));
    await tester.pump();
    expect(server.sent.last.payload, {'hitId': 'h1', 'action': 'abort'});
    await letCommandsTimeOut(tester);
    await letCommandsTimeOut(tester);
  });
}
