import '../../devconnect_client.dart';

/// Reports Riverpod provider events to DevConnect's State tab.
///
/// This package doesn't depend on Riverpod, so it can't hand you a
/// `ProviderObserver` itself: mix this into one of yours (Riverpod 2 or 3).
///
/// ```dart
/// import 'package:flutter_riverpod/flutter_riverpod.dart';
///
/// final class DevConnectObserver extends ProviderObserver
///     with DevConnectRiverpodObserver {}
///
/// ProviderScope(observers: [DevConnectObserver()], child: const MyApp());
/// ```
///
/// Each method takes Riverpod 3's `ProviderObserverContext` or Riverpod 2's
/// provider first, and ignores Riverpod 2's trailing container.
mixin DevConnectRiverpodObserver {
  void didAddProvider(Object? provider, Object? value, [Object? container]) {
    try {
      DevConnectClient.safeReportStateChange(
        stateManager: 'riverpod',
        action: '${DevConnectRiverpodHelper.nameOf(provider)} added',
        nextState: DevConnectRiverpodHelper._toMap(value),
      );
    } catch (_) {}
  }

  void didUpdateProvider(
          Object? provider, Object? previousValue, Object? newValue,
          [Object? container]) =>
      DevConnectRiverpodHelper.reportUpdate(
        providerName: DevConnectRiverpodHelper.nameOf(provider),
        previousValue: previousValue,
        newValue: newValue,
      );

  void didDisposeProvider(Object? provider, [Object? container]) {
    try {
      DevConnectClient.safeReportStateChange(
        stateManager: 'riverpod',
        action: '${DevConnectRiverpodHelper.nameOf(provider)} disposed',
      );
    } catch (_) {}
  }

  void providerDidFail(Object? provider, Object error, StackTrace stackTrace,
      [Object? container]) {
    try {
      final name = DevConnectRiverpodHelper.nameOf(provider);
      DevConnectClient.safeSendLog(
        level: 'error',
        message: '$name failed: $error',
        tag: 'riverpod',
        stackTrace: '$stackTrace',
        metadata: {'provider': name},
      );
    } catch (_) {}
  }
}

/// Reports Riverpod state changes from code of your own.
class DevConnectRiverpodHelper {
  static void reportUpdate({
    required String providerName,
    Object? previousValue,
    Object? newValue,
  }) {
    try {
      DevConnectClient.safeReportStateChange(
        stateManager: 'riverpod',
        action: '$providerName updated',
        previousState: _toMap(previousValue),
        nextState: _toMap(newValue),
      );
    } catch (_) {}
  }

  /// A provider's name, its type when it has none; from the provider or
  /// from Riverpod 3's observer context.
  static String nameOf(Object? provider) {
    var target = provider;
    try {
      target = (provider as dynamic).provider;
    } catch (_) {}
    try {
      if ((target as dynamic).name case final String name) return name;
    } catch (_) {}
    return target.runtimeType.toString();
  }

  static Map<String, dynamic> _toMap(Object? value) {
    if (value == null) return {'value': 'null'};
    if (value is Map<String, dynamic>) return value;
    if (value is Map) {
      return value.map((k, v) => MapEntry(k.toString(), v));
    }
    return {'value': value.toString()};
  }
}
