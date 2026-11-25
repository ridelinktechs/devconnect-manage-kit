import 'dart:async';

import 'package:flutter/services.dart';

import '../devconnect_client.dart';

/// The plugin's native side (Android, iOS). Elsewhere, and in tests, there
/// is none: every call here then quietly does nothing.
const _channel = MethodChannel('devconnect_manage_kit');

/// Android: `ANDROID_ID:packageName`, which differs between two emulators.
Future<String?> nativeDeviceId() async {
  try {
    return await _channel.invokeMethod<String>('deviceId');
  } catch (_) {
    return null;
  }
}

/// Android: whether the app's window has FLAG_SECURE (no screenshots).
Future<bool> isSecureWindow() async {
  try {
    return await _channel.invokeMethod<bool>('isSecure') ?? false;
  } catch (_) {
    return false;
  }
}

var _crashCaptureStarted = false;

/// Reports the native crashes the OS recorded as `client:crash`: Android's
/// exit reasons since the last launch (crash, native crash, ANR), and the
/// crash diagnostics MetricKit delivers on iOS.
Future<void> startNativeCrashCapture() async {
  if (_crashCaptureStarted) return;
  _crashCaptureStarted = true;
  try {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'crash' && call.arguments is Map) {
        _reportCrash(call.arguments as Map);
      }
    });
    final crashes = await _channel.invokeListMethod<Map>('crashes');
    crashes?.forEach(_reportCrash);
  } catch (_) {
    // No native side on this platform.
  }
}

void _reportCrash(Map crash) => DevConnectClient.safeSend('client:crash', {
      'severity': 'crash',
      'runtime': 'native',
      for (final MapEntry(:key, :value) in crash.entries) '$key': value,
    });
