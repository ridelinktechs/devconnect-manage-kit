part of '../ws_message_handler.dart';

extension _PerformanceMessages on WsMessageHandler {
  void _handlePerformance(DCMessage message) {
    final p = message.payload;
    final name = _string(p['metricType']);
    final type = _parseMetricType(name ?? 'custom');
    final entry = PerformanceEntry(
      id: _uniqueOneShotId(message.id),
      deviceId: message.deviceId,
      metricType: type,
      value: switch (p['value']) {
        final num v => v.toDouble(),
        _ => 0.0,
      },
      timestamp: message.timestamp,
      // The Flutter SDK labels every metric; only a custom one needs it.
      label: type == PerformanceMetricType.custom
          ? _text(p['label']) ?? name ?? 'custom'
          : null,
      metadata: _object(p['metadata']),
    );
    _performanceController.add(entry);
  }

  void _handleMemoryLeak(DCMessage message) {
    final p = message.payload;
    final entry = MemoryLeakEntry(
      id: _uniqueOneShotId(message.id),
      deviceId: message.deviceId,
      leakType: _parseLeakType(_string(p['leakType']) ?? 'custom'),
      objectName: _text(p['objectName']) ?? '',
      detail: _text(p['detail']) ?? '',
      severity: _parseLeakSeverity(_string(p['severity']) ?? 'warning'),
      timestamp: message.timestamp,
      stackTrace: _text(p['stackTrace']),
      retainedSizeBytes: _int(p['retainedSizeBytes']),
      metadata: _object(p['metadata']),
    );
    _memoryLeakController.add(entry);
  }

  PerformanceMetricType _parseMetricType(String type) {
    switch (type) {
      case 'fps':
        return PerformanceMetricType.fps;
      case 'frameBuildTime':
      case 'frame_build_time':
        return PerformanceMetricType.frameBuildTime;
      case 'frameRasterTime':
      case 'frame_raster_time':
        return PerformanceMetricType.frameRasterTime;
      case 'memoryUsage':
      case 'memory_usage':
        return PerformanceMetricType.memoryUsage;
      case 'memoryPeak':
      case 'memory_peak':
        return PerformanceMetricType.memoryPeak;
      case 'memoryAllocationRate':
      case 'memory_allocation_rate':
        return PerformanceMetricType.memoryAllocationRate;
      case 'cpuUsage':
      case 'cpu_usage':
        return PerformanceMetricType.cpuUsage;
      case 'jankFrame':
      case 'jank_frame':
        return PerformanceMetricType.jankFrame;
      case 'networkActivity':
      case 'network_activity':
        return PerformanceMetricType.networkActivity;
      case 'startupTime':
      case 'startup_time':
        return PerformanceMetricType.startupTime;
      case 'batteryLevel':
      case 'battery_level':
        return PerformanceMetricType.batteryLevel;
      case 'thermalState':
      case 'thermal_state':
        return PerformanceMetricType.thermalState;
      case 'threadCount':
      case 'thread_count':
        return PerformanceMetricType.threadCount;
      case 'diskRead':
      case 'disk_read':
        return PerformanceMetricType.diskRead;
      case 'diskWrite':
      case 'disk_write':
        return PerformanceMetricType.diskWrite;
      case 'anr':
        return PerformanceMetricType.anr;
      default:
        return PerformanceMetricType.custom;
    }
  }

  /// [type] in snake_case (what the SDKs send) or camelCase.
  MemoryLeakType _parseLeakType(String type) {
    final name = type.replaceAll('_', '').toLowerCase();
    return MemoryLeakType.values.firstWhere(
      (t) => t.name.toLowerCase() == name,
      orElse: () => MemoryLeakType.custom,
    );
  }

  /// A step of a running benchmark, `{benchmarkId, title, timestamp}`
  /// (plus `delta` from some SDKs), where benchmarkId is the benchmark's
  /// id (iOS) or title (Flutter). Older Flutter SDKs sent the benchmark's
  /// title as `title` and the step's as `step`. Kept for the
  /// `client:benchmark` that ends the run — here, where messages are
  /// still in the order they came.
  void _handleBenchmarkStep(DCMessage message) {
    final p = message.payload;
    final legacy = p.containsKey('step');
    final benchmark = _text(legacy ? p['title'] : p['benchmarkId']);
    if (benchmark == null) return;
    final steps = _pendingBenchmarkSteps['${message.deviceId}/$benchmark'] ??=
        [];
    steps.add({
      'title': _text(legacy ? p['step'] : p['title']) ?? '',
      'timestamp': _int(p['timestamp']) ?? message.timestamp,
      'delta': ?_int(p['delta']),
    });
    // Steps of runs that never end must not pile up.
    if (steps.length > 500) steps.removeAt(0);
    if (_pendingBenchmarkSteps.length > 64) {
      _pendingBenchmarkSteps.remove(_pendingBenchmarkSteps.keys.first);
    }
  }

  /// A finished benchmark, given the steps sent ahead of it (filed under
  /// its id or its title) when it lists none itself.
  void _handleBenchmark(DCMessage message) {
    final p = message.payload;
    final early = [
      for (final benchmark in [p['id'], p['title']])
        if (benchmark != null)
          _pendingBenchmarkSteps.remove(
            '${message.deviceId}/${_text(benchmark)}',
          ),
    ].nonNulls.firstOrNull;
    final listed = p['steps'] is List && (p['steps'] as List).isNotEmpty;
    _benchmarkController.add({
      ...p,
      'deviceId': message.deviceId,
      if (!listed && early != null) 'steps': early,
    });
  }

  MemoryLeakSeverity _parseLeakSeverity(String severity) {
    switch (severity) {
      case 'info':
        return MemoryLeakSeverity.info;
      case 'critical':
        return MemoryLeakSeverity.critical;
      default:
        return MemoryLeakSeverity.warning;
    }
  }
}
