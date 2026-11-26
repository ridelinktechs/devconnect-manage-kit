import 'package:devconnect_manage_kit/devconnect_manage_kit.dart';
import 'package:devconnect_manage_kit/src/plugins/error_monitor.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Messages of the errors reported so far.
List<Object?> _reported() => [
      for (final m in DevConnectClient.queuedMessages)
        if (m['type'] == 'client:error') (m['payload'] as Map)['message'],
    ];

void main() {
  FlutterExceptionHandler? flutterOnError;
  setUp(() {
    DevConnectClient.queuedMessages.clear();
    flutterOnError = FlutterError.onError;
  });
  tearDown(() {
    stopErrorMonitor();
    FlutterError.onError = flutterOnError;
  });

  test('reports errors, then hands them to the handlers already set', () {
    final flutterErrors = <FlutterErrorDetails>[];
    final asyncErrors = <Object>[];
    FlutterError.onError = flutterErrors.add;
    PlatformDispatcher.instance.onError = (error, stack) {
      asyncErrors.add(error);
      return true;
    };
    startErrorMonitor(const ErrorMonitorOptions(capturePlatformErrors: false));

    final details = FlutterErrorDetails(exception: StateError('build failed'));
    FlutterError.onError!(details);
    final error = StateError('request failed');
    expect(
        PlatformDispatcher.instance.onError!(error, StackTrace.empty), isTrue);

    expect(flutterErrors, [details]);
    expect(asyncErrors, [error]);
    expect(
        _reported(), ['Bad state: build failed', 'Bad state: request failed']);
  });

  /// Runs [body] with a quiet base error handler, restoring the test's.
  Future<void> withHandlers(Future<void> Function() body) async {
    final testHandler = FlutterError.onError;
    try {
      FlutterError.onError = (_) {};
      startErrorMonitor(const ErrorMonitorOptions(capturePlatformErrors: false));
      await body();
    } finally {
      stopErrorMonitor();
      FlutterError.onError = testHandler;
    }
  }

  testWidgets(
      'a handler the app sets after start (Crashlytics) is wrapped once the '
      'first frame is out', (tester) => withHandlers(() async {
        final seen = <String>[];
        FlutterError.onError = (details) => seen.add(details.exceptionAsString());
        FlutterError.onError!(FlutterErrorDetails(exception: StateError('early')));
        expect(_reported(), isEmpty);

        await tester.pumpWidget(const SizedBox());
        FlutterError.onError!(FlutterErrorDetails(
          exception: StateError('boom'),
          informationCollector: () => [DiagnosticsNode.message('while loading x')],
        ));
        expect(seen, ['Bad state: early', 'Bad state: boom']);
        expect(_reported(), ['Bad state: boom']);
        final error = DevConnectClient.queuedMessages
            .lastWhere((m) => m['type'] == 'client:error')['payload'] as Map;
        expect(error['runtime'], 'dart');
        expect(error['metadata']['information'], 'while loading x');
      }));

  testWidgets(
      'an app handler that chains to DevConnect\'s, wrapped again, still '
      'reports an error once', (tester) => withHandlers(() async {
        final devConnect = FlutterError.onError!;
        FlutterError.onError = (details) => devConnect(details);
        await tester.pumpWidget(const SizedBox());
        FlutterError.onError!(FlutterErrorDetails(exception: StateError('once')));
        expect(_reported(), ['Bad state: once']);
      }));

  test('without an app handler, an async error stays unhandled', () {
    PlatformDispatcher.instance.onError = null;
    startErrorMonitor(const ErrorMonitorOptions(capturePlatformErrors: false));

    expect(
      PlatformDispatcher.instance.onError!(StateError('x'), StackTrace.empty),
      isFalse,
    );
    expect(_reported(), ['Bad state: x']);
  });
}
