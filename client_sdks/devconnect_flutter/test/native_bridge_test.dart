import 'package:devconnect_manage_kit/devconnect_manage_kit.dart';
import 'package:devconnect_manage_kit/src/core/native_bridge.dart';
import 'package:devconnect_manage_kit/src/layout_inspector.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const _channel = MethodChannel('devconnect_manage_kit');

/// Payloads of the queued (pre-init) `client:crash` messages.
List<Map<String, dynamic>> _crashes() => [
      for (final m in DevConnectClient.queuedMessages)
        if (m['type'] == 'client:crash') m['payload'] as Map<String, dynamic>,
    ];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    DevConnectClient.queuedMessages.clear();
    messenger.setMockMethodCallHandler(_channel, (call) async {
      switch (call.method) {
        case 'deviceId':
          return 'a1b2c3:com.example.app';
        case 'isSecure':
          return true;
        case 'crashes':
          return [
            {
              'platform': 'android',
              'source': 'android.anr',
              'message': 'App not responding (ANR)',
              'stackTrace': '"main" prio=5 tid=1 Blocked',
              'metadata': {'reason': 'anr', 'timestamp': 1764000000000},
            },
          ];
      }
      return null;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(_channel, null));

  test(
      'native crashes, recorded before launch or pushed later, go out as '
      'client:crash', () async {
    await startNativeCrashCapture();
    await messenger.handlePlatformMessage(
      _channel.name,
      _channel.codec.encodeMethodCall(const MethodCall('crash', {
        'platform': 'ios',
        'source': 'ios.metrickit',
        'message': 'App crashed: signal 11',
      })),
      (_) {},
    );

    expect(_crashes(), [
      {
        'severity': 'crash',
        'runtime': 'native',
        'platform': 'android',
        'source': 'android.anr',
        'message': 'App not responding (ANR)',
        'stackTrace': '"main" prio=5 tid=1 Blocked',
        'metadata': {'reason': 'anr', 'timestamp': 1764000000000},
      },
      {
        'severity': 'crash',
        'runtime': 'native',
        'platform': 'ios',
        'source': 'ios.metrickit',
        'message': 'App crashed: signal 11',
      },
    ]);
    expect(await nativeDeviceId(), 'a1b2c3:com.example.app');
  });

  testWidgets('a secure window is never photographed', (tester) async {
    await tester.pumpWidget(const Directionality(
      textDirection: TextDirection.ltr,
      child: Text('balance: 1,000'),
    ));
    final layout =
        await tester.runAsync(() => captureLayout()) as Map<String, dynamic>;
    expect(layout['screenshot'], isNull);
    expect(layout['root'], isNotNull);
  });
}
