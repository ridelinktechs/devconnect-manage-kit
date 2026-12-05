import 'dart:async';
import 'dart:convert';

import '../../devconnect_client.dart';

/// Reports GetX state to DevConnect without depending on `get`.
///
/// ```dart
/// final count = 0.obs;
/// final sub = DevConnectGetX.observe('count', count);
///
/// GetMaterialApp(
///   logWriterCallback: DevConnectGetX.logWriter, // controllers, routes
///   home: const HomePage(),
/// );
/// ```
class DevConnectGetX {
  DevConnectGetX._();

  /// Reports each new value of [rx] (an `Rx`, `RxInt`, `RxList`… — any
  /// object with `value` and `listen`) as a `getx` state change named
  /// [name]. Cancel the returned subscription to stop.
  static StreamSubscription<dynamic> observe(String name, dynamic rx) {
    var previous = _snapshot(rx.value);
    return rx.listen((dynamic value) {
      final next = _snapshot(value);
      DevConnectClient.safeReportStateChange(
        stateManager: 'getx',
        action: '$name changed',
        previousState: previous,
        nextState: next,
      );
      previous = next;
    }) as StreamSubscription<dynamic>;
  }

  /// GetX's `logWriterCallback`: its own logs (controllers created and
  /// deleted, route changes) go to the desktop's Console.
  static void logWriter(String text, {bool isError = false}) =>
      DevConnectClient.safeSendLog(
        level: isError ? 'error' : 'debug',
        message: text,
        tag: 'GetX',
      );

  /// A copy of [value] as it is now: an RxList changes in place.
  static Map<String, dynamic> _snapshot(Object? value) {
    try {
      final copy = jsonDecode(jsonEncode(value));
      return copy is Map<String, dynamic> ? copy : {'value': copy};
    } catch (_) {
      return {'value': '$value'};
    }
  }
}
