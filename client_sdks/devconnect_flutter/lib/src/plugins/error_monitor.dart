import 'dart:async';
import 'dart:io';
import 'dart:ui' show ErrorCallback;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../core/native_bridge.dart';
import '../devconnect_client.dart';

bool _running = false;

/// The handlers this monitor installed last, to tell whether the app
/// replaced them.
FlutterExceptionHandler? _flutterHandler;
ErrorCallback? _dispatcherHandler;

/// Set while a DevConnect handler hands an error on: an earlier handler of
/// ours further down the chain then doesn't report it again.
bool _handingOn = false;

class ErrorMonitorOptions {
  final bool captureFlutterErrors;
  final bool captureDartErrors;
  final bool capturePlatformErrors;
  final int maxErrors;

  const ErrorMonitorOptions({
    this.captureFlutterErrors = true,
    this.captureDartErrors = true,
    this.capturePlatformErrors = true,
    this.maxErrors = 100,
  });
}

void startErrorMonitor([ErrorMonitorOptions opts = const ErrorMonitorOptions()]) {
  if (_running) return;
  _running = true;

  _wrapHandlers(opts);
  // Crashlytics and the like set their own handlers in the app's main,
  // after this: wrap those too once the first frame is out.
  try {
    WidgetsBinding.instance.addPostFrameCallback((_) => _wrapHandlers(opts));
  } catch (_) {}

  // Native crashes recorded by the OS (Android exit reasons, iOS MetricKit)
  if (opts.capturePlatformErrors) unawaited(startNativeCrashCapture());
}

/// Puts a reporting handler in front of whatever handles errors now; it
/// hands each error on to that one.
void _wrapHandlers(ErrorMonitorOptions opts) {
  if (!_running) return;

  if (opts.captureFlutterErrors &&
      (_flutterHandler == null || FlutterError.onError != _flutterHandler)) {
    final previous = FlutterError.onError;
    FlutterError.onError = _flutterHandler = (FlutterErrorDetails details) {
      _report(
        () => _sendError(
          severity: details.library != null ? 'error' : 'fatal',
          message: details.exceptionAsString(),
          stackTrace: details.stack?.toString(),
          source: details.library ?? 'flutter',
          metadata: {
            if (details.context != null) 'context': details.context.toString(),
            if (_information(details) case final information?)
              'information': information,
          },
        ),
        () => (previous ?? FlutterError.presentError)(details),
      );
    };
  }

  // Platform dispatcher error handler (uncaught async Dart errors)
  if (opts.captureDartErrors &&
      (_dispatcherHandler == null ||
          PlatformDispatcher.instance.onError != _dispatcherHandler)) {
    final previous = PlatformDispatcher.instance.onError;
    PlatformDispatcher.instance.onError = _dispatcherHandler = (error, stack) {
      var handled = false;
      _report(
        () => _sendError(
          severity: 'fatal',
          message: error.toString(),
          stackTrace: stack.toString(),
          source: 'dart.isolate',
        ),
        () => handled = previous?.call(error, stack) ?? false,
      );
      return handled;
    };
  }
}

/// Reports an error, unless one of our handlers further up the chain
/// already did, then hands it on.
void _report(void Function() report, void Function() handOn) {
  final nested = _handingOn;
  if (!nested) report();
  _handingOn = true;
  try {
    handOn();
  } finally {
    _handingOn = nested;
  }
}

/// What the error's `informationCollector` says, one node per line.
String? _information(FlutterErrorDetails details) {
  try {
    final collector = details.informationCollector;
    if (collector == null) return null;
    return [for (final node in collector()) node.toString()].join('\n');
  } catch (_) {
    return null;
  }
}

void stopErrorMonitor() {
  // The handlers stay in the chain and only hand errors on from now on.
  _running = false;
}

String _getPlatform() {
  if (Platform.isAndroid) return 'android';
  if (Platform.isIOS) return 'ios';
  if (Platform.isMacOS) return 'macos';
  if (Platform.isWindows) return 'windows';
  if (Platform.isLinux) return 'linux';
  return 'unknown';
}

void _sendError({
  required String severity,
  required String message,
  String? stackTrace,
  String? source,
  Map<String, dynamic>? metadata,
}) {
  if (!_running) return;

  // Skip DevConnect internal errors
  if (message.contains('DevConnect') || message.contains('[DC_')) return;

  DevConnectClient.safeSend('client:error', {
    'platform': _getPlatform(),
    'runtime': 'dart',
    'severity': severity,
    'message': message,
    if (stackTrace != null) 'stackTrace': stackTrace,
    if (source != null) 'source': source,
    'deviceInfo': _getDeviceInfo(),
    if (metadata != null) 'metadata': metadata,
  });
}

String _getDeviceInfo() {
  try {
    return '${Platform.operatingSystem} ${Platform.operatingSystemVersion}';
  } catch (_) {
    return Platform.operatingSystem;
  }
}
