import '../interceptors/network/mock_server_interceptor.dart' as mock_helper;
import '../plugins/app_benchmark.dart' as app_bench;
import '../plugins/memory_leak_detector.dart' as memory_detector;
import '../plugins/performance_monitor.dart' as perf_monitor;

/// Internal: what `DevConnect.init` starts once the client exists.
void startPlugins({
  required bool autoPerformance,
  required bool autoMemoryLeak,
  required bool autoBenchmark,
}) {
  // Desktop mock rules (`server:mock_rules_update`) apply without app code.
  mock_helper.installMockServerInterceptor();

  // Auto-start monitoring plugins
  if (autoPerformance) perf_monitor.startPerformanceMonitor();
  if (autoMemoryLeak) memory_detector.startMemoryLeakDetector();
  if (autoBenchmark) app_bench.setupAppBenchmark();
}
