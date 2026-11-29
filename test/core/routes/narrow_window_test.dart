import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:devconnect_manage_tool/app.dart';
import 'package:devconnect_manage_tool/components/layout/sidebar.dart';
import 'package:devconnect_manage_tool/core/providers/locale_provider.dart';
import 'package:devconnect_manage_tool/core/routes/app_router.dart';
import 'package:devconnect_manage_tool/features/console/provider/console_providers.dart';
import 'package:devconnect_manage_tool/features/error_inspector/provider/error_providers.dart';
import 'package:devconnect_manage_tool/features/network_inspector/provider/network_providers.dart';
import 'package:devconnect_manage_tool/features/state_inspector/provider/state_providers.dart';
import 'package:devconnect_manage_tool/models/device_info.dart';
import 'package:devconnect_manage_tool/models/log/error_event.dart';
import 'package:devconnect_manage_tool/models/log/log_entry.dart';
import 'package:devconnect_manage_tool/models/network/network_entry.dart';
import 'package:devconnect_manage_tool/models/state/state_change.dart';
import 'package:devconnect_manage_tool/server/providers/server_providers.dart';

import '../../helpers/fake_ws_server.dart';

/// A server already running, so the app doesn't start a real one.
class _Server extends FakeWsServer {
  @override
  bool get isRunning => true;

  @override
  int get port => 9090;
}

class _Locale extends LocaleNotifier {
  _Locale(this.locale);
  final Locale locale;

  @override
  Locale build() => locale;
}

class _Logs extends ConsoleNotifier {
  @override
  List<LogEntry> build() => [
    LogEntry(
      id: 'l1',
      deviceId: 'dev',
      level: LogLevel.warn,
      message: 'Checkout failed: the payment provider timed out',
      tag: 'payments',
      timestamp: 1000,
    ),
  ];
}

class _Requests extends NetworkNotifier {
  @override
  List<NetworkEntry> build() => [
    NetworkEntry(
      id: 'n1',
      deviceId: 'dev',
      method: 'POST',
      url: 'https://api.example.com/v1/orders/42/checkout?coupon=WINTER',
      startTime: 2000,
      endTime: 2350,
      duration: 350,
      statusCode: 201,
      requestHeaders: const {'Content-Type': 'application/json'},
      responseHeaders: const {'Content-Type': 'application/json'},
      requestBody: '{"items": 3}',
      responseBody: '{"ok": true}',
      isComplete: true,
      via: 'fetch',
    ),
  ];
}

class _Errors extends ErrorNotifier {
  @override
  List<ErrorEvent> build() => const [
    ErrorEvent(
      id: 'e1',
      deviceId: 'dev',
      platform: ErrorPlatform.js,
      severity: ErrorSeverity.error,
      message: 'TypeError: undefined is not an object',
      timestamp: 3000,
      source: 'ErrorUtils',
      deviceInfo: 'android 34 | sdk_gphone64_arm64',
    ),
  ];
}

class _Changes extends StateChangesNotifier {
  @override
  List<StateChange> build() => const [
    StateChange(
      id: 's1',
      deviceId: 'dev',
      stateManagerType: 'redux',
      actionName: 'cart/addItem',
      timestamp: 4000,
    ),
  ];
}

/// Roboto from the Flutter SDK under the families the theme asks for, so
/// text is as wide as in the app rather than one em per glyph.
final _fonts =
    '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';

Future<void> _loadRealFonts() async {
  final dir = _fonts;
  for (final family in ['Inter_regular', 'JetBrainsMono_regular']) {
    final loader = FontLoader(family);
    for (final file in ['Roboto-Regular.ttf', 'Roboto-Bold.ttf']) {
      final font = File('$dir/$file');
      if (font.existsSync()) {
        loader.addFont(
          Future.value(ByteData.sublistView(font.readAsBytesSync())),
        );
      }
    }
    await loader.load();
  }
}

void main() {
  setUpAll(_loadRealFonts);

  // The longest translations, at the smallest window the app allows.
  for (final locale in const [Locale('fr'), Locale('vi')]) {
    testWidgets(
      'every page fits a 900 × 600 window in ${locale.languageCode}',
      // With the one-em test font every label is far wider than in the app.
      skip: !File('$_fonts/Roboto-Regular.ttf').existsSync(),
      (tester) async {
        // Desktop density: no 48 px touch targets around icon buttons.
        debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        tester.view.physicalSize = const Size(900, 600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final server = _Server();
        appRouter.go('/all');
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              wsServerProvider.overrideWithValue(server),
              localeProvider.overrideWith(() => _Locale(locale)),
              consoleEntriesProvider.overrideWith(_Logs.new),
              networkEntriesProvider.overrideWith(_Requests.new),
              errorEntriesProvider.overrideWith(_Errors.new),
              stateChangesProvider.overrideWith(_Changes.new),
            ],
            child: const DevConnectApp(),
          ),
        );
        server.connect(
          const DeviceInfo(
            deviceId: 'dev',
            deviceName: 'Pixel 8 Pro',
            platform: 'react_native',
            osVersion: 'Android 15',
            appName: 'Shop',
            appVersion: '2.4.1',
          ),
        );
        await tester.pump();

        final overflows = <String>[];
        final previous = FlutterError.onError;
        String page = '';
        FlutterError.onError = (details) {
          final where = RegExp(r'lib/[\w/]+\.dart:\d+').firstMatch('$details');
          overflows.add(
            '$page: ${details.exceptionAsString().split('\n').first} '
            '(${where?[0]})',
          );
        };
        addTearDown(() => FlutterError.onError = previous);

        for (final item in sidebarItems) {
          page = item.routePath;
          appRouter.go(page);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
        }
        // Detail panels open beside the list: the narrowest layouts.
        for (final (route, row) in [
          ('/network', 'checkout'),
          ('/console', 'Checkout failed'),
          ('/errors', 'TypeError'),
          ('/all', 'checkout'),
          ('/all', 'TypeError'),
        ]) {
          page = '$route detail';
          appRouter.go(route);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          await tester.tap(find.textContaining(row).first);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
        }
        FlutterError.onError = previous;
        debugDefaultTargetPlatformOverride = null;
        expect(overflows, isEmpty);
      },
    );
  }
}
