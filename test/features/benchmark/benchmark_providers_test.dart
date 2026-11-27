import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:devconnect_manage_tool/core/constants/ws_constants.dart';
import 'package:devconnect_manage_tool/features/benchmark/provider/benchmark_providers.dart';
import 'package:devconnect_manage_tool/models/log/benchmark_entry.dart';
import 'package:devconnect_manage_tool/server/providers/server_providers.dart';
import 'package:devconnect_manage_tool/server/ws_message_handler.dart';

import '../../helpers/fake_ws_server.dart';

void main() {
  late FakeWsServer server;
  late WsMessageHandler handler;
  late ProviderContainer container;

  setUp(() {
    server = FakeWsServer();
    handler = WsMessageHandler(server: server);
    container = ProviderContainer(
      overrides: [wsMessageHandlerProvider.overrideWithValue(handler)],
    );
    container.read(benchmarkEntriesProvider);
  });
  tearDown(() {
    container.dispose();
    handler.dispose();
  });

  Future<List<BenchmarkEntry>> send(List<(String, Map<String, dynamic>)> m) {
    for (final (type, payload) in m) {
      server.emit(deviceMessage(type, payload));
    }
    return Future<void>.delayed(
      Duration.zero,
    ).then((_) => container.read(benchmarkEntriesProvider));
  }

  List<(String, int, int?)> steps(BenchmarkEntry e) => [
    for (final s in e.steps) (s.title, s.timestamp, s.delta),
  ];

  test(
    'canonical steps come with the benchmark, timed from the one before',
    () async {
      final [entry] = await send([
        (
          WsMessageTypes.clientBenchmarkStep,
          {'benchmarkId': 'b1', 'title': 'fetched', 'timestamp': 1100},
        ),
        (
          WsMessageTypes.clientBenchmark,
          {
            'id': 'b1',
            'title': 'loadUser',
            'startTime': 1000,
            'endTime': 1500,
            'duration': 500,
            'steps': [
              {'title': 'fetched', 'timestamp': 1100},
              {'title': 'parsed', 'timestamp': 1300},
            ],
          },
        ),
      ]);
      expect(entry.id, 'b1');
      expect(steps(entry), [('fetched', 1100, 100), ('parsed', 1300, 200)]);
    },
  );

  test(
    'steps an older Flutter SDK sent on their own join their benchmark',
    () async {
      final [entry] = await send([
        for (final (step, t) in [
          ('Dart VM Initialized', 1010),
          ('First Frame', 1040),
        ])
          (
            WsMessageTypes.clientBenchmarkStep,
            {'title': 'App Startup', 'step': step, 'timestamp': t},
          ),
        (
          WsMessageTypes.clientBenchmark,
          {'title': 'App Startup', 'startTime': 1000, 'endTime': 1100},
        ),
      ]);
      expect(steps(entry), [
        ('Dart VM Initialized', 1010, 10),
        ('First Frame', 1040, 30),
      ]);
    },
  );

  test(
    'steps filed under the benchmark title join it when it sends none',
    () async {
      final [entry] = await send([
        (
          WsMessageTypes.clientBenchmarkStep,
          {
            'benchmarkId': 'Screen: Home',
            'title': 'First Paint',
            'timestamp': 7,
          },
        ),
        (
          WsMessageTypes.clientBenchmark,
          {'title': 'Screen: Home', 'startTime': 5, 'steps': <Object>[]},
        ),
      ]);
      expect(steps(entry), [('First Paint', 7, 2)]);
    },
  );

  test('benchmarks without an id never share one', () async {
    final entries = await send([
      for (var i = 0; i < 2; i++)
        (WsMessageTypes.clientBenchmark, {'title': 'tap', 'startTime': 1}),
    ]);
    expect(entries.map((e) => e.id).toSet(), hasLength(2));
  });
}
