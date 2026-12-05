import 'package:devconnect_manage_kit/devconnect_manage_kit.dart';
import 'package:devconnect_manage_kit/src/plugins/app_benchmark.dart';
import 'package:devconnect_manage_kit/src/plugins/memory_leak_detector.dart';
import 'package:devconnect_manage_kit/src/plugins/performance_monitor.dart';
import 'package:flutter_test/flutter_test.dart';

/// Payloads of the queued (pre-init) messages of [type].
List<Map<String, dynamic>> _sent(String type) => [
      for (final m in DevConnectClient.queuedMessages)
        if (m['type'] == type) m['payload'] as Map<String, dynamic>,
    ];

void main() {
  setUp(() => DevConnectClient.queuedMessages.clear());

  test('FPS counts the time frames were drawn in, not idle gaps', () {
    // Three frames 1/60 s apart, a second of nothing, then one more.
    expect(renderedFps([0, 16667, 33334, 1033334, 1050000]), closeTo(60, 0.1));
    expect(renderedFps([0, 500000]), isNull);
    expect(renderedFps([42]), isNull);
  });

  test('memory growth is reported after a full rising window, once', () {
    final growth = MemoryGrowth(20, 3);
    expect([100.0, 110.0].map(growth.add), [null, null]);
    expect(growth.add(125), (from: 100.0, to: 125.0));
    // Still growing, but not 20 MB past what was reported.
    expect([130.0, 135.0, 140.0].map(growth.add), [null, null, null]);
    expect([150.0, 160.0].map(growth.add), [null, null]);
    expect(growth.add(175), (from: 150.0, to: 175.0));
    // Up and down is not a leak.
    expect([300.0, 250.0, 400.0].map(growth.add), [null, null, null]);
  });

  test('a benchmark sends its steps, each as a canonical step event', () async {
    expect(await benchmarkAsync('load', () async => 7), 7);
    final steps = _sent('client:benchmark:step');
    expect([for (final s in steps) (s['benchmarkId'], s['title'])],
        [('load', 'Start'), ('load', 'Complete')]);
    expect(steps.every((s) => s['timestamp'] is int), isTrue);
    final summary = _sent('client:benchmark').single;
    expect(summary['title'], 'load');
    expect([for (final s in summary['steps'] as List) s['title']],
        ['Start', 'Complete']);
  });
}
