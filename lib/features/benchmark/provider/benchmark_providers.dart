import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/providers/retention_provider.dart';
import '../../../core/utils/collections/list_retention.dart';
import '../../../core/utils/collections/retention_capped.dart';
import '../../../models/log/benchmark_entry.dart';
import '../../../server/providers/server_providers.dart';

final benchmarkEntriesProvider =
    NotifierProvider<BenchmarkNotifier, List<BenchmarkEntry>>(
        BenchmarkNotifier.new);

/// Total benchmark entries ever received by [BenchmarkNotifier],
/// including ones dropped by the retention cap.
///
/// Watches [benchmarkEntriesProvider] (not just the notifier) so this
/// rebuilds every time a new entry is appended — the notifier's
/// [BenchmarkNotifier.totalSeen] getter is otherwise non-reactive.
final benchmarkTotalSeenProvider = Provider<int>((ref) {
  ref.watch(benchmarkEntriesProvider); // subscribe to state changes
  return ref.read(benchmarkEntriesProvider.notifier).totalSeen;
});

/// Source-cached list (capped to the user's retention limit) plus the
/// lifetime total (including dropped entries).
final benchmarkDisplayProvider =
    Provider<RetentionCapped<BenchmarkEntry>>((ref) {
  final all = ref.watch(benchmarkEntriesProvider);
  final limit = ref.watch(retentionLimitProvider.select((p) => p.limit));
  final totalSeen = ref.watch(benchmarkTotalSeenProvider);
  return applyRetentionCap(all, limit, totalSeen: totalSeen);
});

final filteredBenchmarkEntriesProvider =
    Provider<List<BenchmarkEntry>>((ref) {
  final entries = ref.watch(benchmarkDisplayProvider).items;
  final selectedDevice = ref.watch(selectedDeviceProvider);
  final shows = ref.watch(shownDeviceProvider);
  final search = ref.watch(benchmarkSearchProvider).toLowerCase();

  return entries.where((e) {
    if (selectedDevice == null) return false;
    if (!shows(e.deviceId)) return false;
    if (search.isNotEmpty && !e.title.toLowerCase().contains(search)) {
      return false;
    }
    return true;
  }).toList();
});

final benchmarkSearchProvider =
    NotifierProvider<_BenchmarkSearchNotifier, String>(
  _BenchmarkSearchNotifier.new,
);

class _BenchmarkSearchNotifier extends Notifier<String> {
  @override
  String build() => '';

  void set(String v) => state = v;
}

/// Stats
final benchmarkStatsProvider = Provider<BenchmarkStats>((ref) {
  final entries = ref.watch(filteredBenchmarkEntriesProvider);
  if (entries.isEmpty) return const BenchmarkStats();

  final durations = entries
      .where((e) => e.duration != null)
      .map((e) => e.duration!)
      .toList();

  if (durations.isEmpty) return BenchmarkStats(total: entries.length);

  durations.sort();
  final avg = durations.reduce((a, b) => a + b) / durations.length;

  return BenchmarkStats(
    total: entries.length,
    avgDuration: avg,
    minDuration: durations.first.toDouble(),
    maxDuration: durations.last.toDouble(),
    p50Duration: durations[durations.length ~/ 2].toDouble(),
  );
});

class BenchmarkStats {
  final int total;
  final double avgDuration;
  final double minDuration;
  final double maxDuration;
  final double p50Duration;

  const BenchmarkStats({
    this.total = 0,
    this.avgDuration = 0,
    this.minDuration = 0,
    this.maxDuration = 0,
    this.p50Duration = 0,
  });
}

class BenchmarkNotifier extends Notifier<List<BenchmarkEntry>> {
  /// Total benchmark entries ever received, including ones dropped by the cap.
  int _totalSeen = 0;
  int get totalSeen => _totalSeen;

  static const _uuid = Uuid();

  @override
  List<BenchmarkEntry> build() {
    final handler = ref.watch(wsMessageHandlerProvider);
    final sub = handler.onBenchmark.listen(_add);
    ref.onDispose(sub.cancel);
    return [];
  }

  void _add(Map<String, dynamic> data) {
    final startTime = _int(data['startTime']) ?? 0;
    // Canonical steps carry no delta: the time since the step before.
    final steps = <BenchmarkStep>[];
    var previous = startTime;
    if (data['steps'] case final List sent) {
      for (final s in sent.whereType<Map>()) {
        final timestamp = _int(s['timestamp']) ?? previous;
        steps.add(BenchmarkStep(
          title: '${s['title'] ?? ''}',
          timestamp: timestamp,
          delta: _int(s['delta']) ?? timestamp - previous,
        ));
        previous = timestamp;
      }
    }

    final entry = BenchmarkEntry(
      id: data['id'] is String ? data['id'] as String : _uuid.v4(),
      deviceId: '${data['deviceId'] ?? ''}',
      title: data['title'] is String ? data['title'] as String : 'Benchmark',
      startTime: startTime,
      endTime: _int(data['endTime']),
      duration: _int(data['duration']),
      steps: steps,
    );

    final limit = ref.read(retentionLimitProvider).limit ?? kRetentionSafetyCap;
    state = truncateList([...state, entry], limit);
    _totalSeen++;
  }

  static int? _int(Object? v) => v is num ? v.toInt() : null;

  void clear() => state = [];

  void clearDevice(String deviceId) =>
      state = state.where((e) => e.deviceId != deviceId).toList();
}