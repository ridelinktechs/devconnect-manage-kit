import 'dart:ui' show PlatformDispatcher;

import 'package:devconnect_manage_kit/devconnect_manage_kit.dart';
import 'package:devconnect_manage_kit/src/plugins/error_monitor.dart';
import 'package:flutter_test/flutter_test.dart';

// A file of its own: the monitor keeps its handlers for the whole isolate,
// so a test that set a handler first would hide this case.
void main() {
  test('without an app handler, an async error is reported and stays unhandled',
      () {
    PlatformDispatcher.instance.onError = null;
    startErrorMonitor(const ErrorMonitorOptions(capturePlatformErrors: false));

    expect(
      PlatformDispatcher.instance.onError!(StateError('x'), StackTrace.empty),
      isFalse,
    );
    expect([
      for (final m in DevConnectClient.queuedMessages)
        if (m['type'] == 'client:error') (m['payload'] as Map)['message'],
    ], [
      'Bad state: x'
    ]);
  });
}
