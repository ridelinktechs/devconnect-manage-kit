import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';

import '../devconnect_client.dart';

bool _running = false;
Timer? _checkTimer;
MemoryGrowth? _growth;

/// Startup grows memory on its own: samples start after this.
const _settle = Duration(seconds: 30);

class MemoryLeakDetectorOptions {
  final int checkInterval;
  final double heapGrowthThresholdMB;
  final int maxSnapshots;

  const MemoryLeakDetectorOptions({
    this.checkInterval = 10000,
    this.heapGrowthThresholdMB = 20.0,
    this.maxSnapshots = 10,
  });
}

/// Watches process memory (RSS) samples for leak-like growth: every one
/// of the last [window] samples higher than the one before, by more than
/// [thresholdMB] in all. Reported once per episode: the next report needs
/// another [thresholdMB] above the level last reported.
@visibleForTesting
class MemoryGrowth {
  MemoryGrowth(this.thresholdMB, this.window);

  final double thresholdMB;
  final int window;
  final samples = <double>[];
  double? _reportedAt;

  /// Adds a sample (MB); the growth to report, or null.
  ({double from, double to})? add(double mb) {
    samples.add(mb);
    if (samples.length > window) samples.removeAt(0);
    if (samples.length < window) return null;
    for (var i = 1; i < samples.length; i++) {
      if (samples[i] <= samples[i - 1]) return null;
    }
    final from = samples.first;
    if (mb - from <= thresholdMB) return null;
    final reportedAt = _reportedAt;
    if (reportedAt != null && mb - reportedAt <= thresholdMB) return null;
    _reportedAt = mb;
    samples.clear();
    return (from: from, to: mb);
  }
}

void startMemoryLeakDetector([MemoryLeakDetectorOptions opts = const MemoryLeakDetectorOptions()]) {
  if (_running) return;
  _running = true;
  _growth = MemoryGrowth(opts.heapGrowthThresholdMB, opts.maxSnapshots);
  final settled = DateTime.now().add(_settle);

  // ---- Track app lifecycle for background detection ----
  WidgetsBinding.instance.addObserver(_MemoryLeakLifecycleObserver(settled));

  // ---- Periodic memory growth check ----
  _checkTimer = Timer.periodic(Duration(milliseconds: opts.checkInterval), (_) {
    if (!_running || DateTime.now().isBefore(settled)) return;
    _checkGrowth();
  });
}

void stopMemoryLeakDetector() {
  _running = false;
  _checkTimer?.cancel();
  _checkTimer = null;
  _growth = null;
}

void _checkGrowth() {
  final growth = _growth;
  final double rssMB;
  try {
    final rss = ProcessInfo.currentRss;
    if (growth == null || rss <= 0) return;
    rssMB = rss / 1024 / 1024;
  } catch (_) {
    return;
  }

  final samples = [for (final s in growth.samples) (s * 10).roundToDouble() / 10];
  final grew = growth.add(rssMB);
  if (grew == null) return;
  final mb = grew.to - grew.from;
  DevConnectClient.safeSend('client:memory:leak', {
    'leakType': 'custom',
    'severity': mb > growth.thresholdMB * 2 ? 'critical' : 'warning',
    'objectName': 'Process memory (RSS)',
    'detail':
        'Memory grew ${mb.round()}MB over ${growth.window} samples in a row (${grew.from.round()}MB → ${grew.to.round()}MB)',
    'retainedSizeBytes': (mb * 1024 * 1024).round(),
    'metadata': {
      'snapshots': [...samples, (rssMB * 10).roundToDouble() / 10],
      'growthMB': (mb * 10).roundToDouble() / 10,
    },
  });
}

class _MemoryLeakLifecycleObserver extends WidgetsBindingObserver {
  _MemoryLeakLifecycleObserver(this.settled);

  final DateTime settled;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && DateTime.now().isAfter(settled)) {
      _checkGrowth();
    }
  }
}
