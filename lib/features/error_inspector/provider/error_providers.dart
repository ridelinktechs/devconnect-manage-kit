import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/retention_provider.dart';
import '../../../core/utils/collections/list_retention.dart';
import '../../../core/utils/collections/retention_capped.dart';
import '../../../models/log/error_event.dart';
import '../../../server/providers/server_providers.dart';

// ---- Error Events ----

final errorEntriesProvider =
    NotifierProvider<ErrorNotifier, List<ErrorEvent>>(
        ErrorNotifier.new);

/// Total errors ever received by [ErrorNotifier], including ones
/// dropped by the retention cap.
///
/// Watches [errorEntriesProvider] (not just the notifier) so this
/// rebuilds every time a new entry is appended — the notifier's
/// [ErrorNotifier.totalSeen] getter is otherwise non-reactive.
final errorTotalSeenProvider = Provider<int>((ref) {
  ref.watch(errorEntriesProvider); // subscribe to state changes
  return ref.read(errorEntriesProvider.notifier).totalSeen;
});

/// Source-cached list (capped to the user's retention limit) plus the
/// lifetime total (including dropped entries).
final errorDisplayProvider =
    Provider<RetentionCapped<ErrorEvent>>((ref) {
  final all = ref.watch(errorEntriesProvider);
  final limit = ref.watch(retentionLimitProvider.select((p) => p.limit));
  final totalSeen = ref.watch(errorTotalSeenProvider);
  return applyRetentionCap(all, limit, totalSeen: totalSeen);
});

final errorSearchProvider =
    NotifierProvider<_ErrorSearchNotifier, String>(
  _ErrorSearchNotifier.new,
);

class _ErrorSearchNotifier extends Notifier<String> {
  @override
  String build() => '';

  void set(String v) => state = v;
}

final errorFilterProvider =
    NotifierProvider<_ErrorFilterNotifier, Set<ErrorPlatform>>(
  _ErrorFilterNotifier.new,
);

class _ErrorFilterNotifier extends Notifier<Set<ErrorPlatform>> {
  @override
  Set<ErrorPlatform> build() => ErrorPlatform.values.toSet();

  void set(Set<ErrorPlatform> v) => state = v;

  void toggle(ErrorPlatform platform) {
    state = state.contains(platform)
        ? state.difference({platform})
        : {...state, platform};
  }
}

final errorSeverityFilterProvider =
    NotifierProvider<_ErrorSeverityFilterNotifier, Set<ErrorSeverity>>(
  _ErrorSeverityFilterNotifier.new,
);

class _ErrorSeverityFilterNotifier extends Notifier<Set<ErrorSeverity>> {
  @override
  Set<ErrorSeverity> build() => ErrorSeverity.values.toSet();

  void set(Set<ErrorSeverity> v) => state = v;

  void toggle(ErrorSeverity severity) {
    state = state.contains(severity)
        ? state.difference({severity})
        : {...state, severity};
  }
}

/// The errors the device and search filters leave, before the platform and
/// severity filters.
final _errorsInViewProvider = Provider<List<ErrorEvent>>((ref) {
  final entries = ref.watch(errorEntriesProvider);
  final search = ref.watch(errorSearchProvider).toLowerCase();
  final selectedDevice = ref.watch(selectedDeviceProvider);
  final shows = ref.watch(shownDeviceProvider);

  return entries.where((e) {
    if (selectedDevice == null) return false;
    if (!shows(e.deviceId)) return false;
    if (search.isNotEmpty) {
      return e.message.toLowerCase().contains(search) ||
          (e.source?.toLowerCase().contains(search) ?? false) ||
          (e.stackTrace?.toLowerCase().contains(search) ?? false);
    }
    return true;
  }).toList();
});

final filteredErrorEntriesProvider = Provider<List<ErrorEvent>>((ref) {
  final platformFilters = ref.watch(errorFilterProvider);
  final severityFilters = ref.watch(errorSeverityFilterProvider);
  return ref
      .watch(_errorsInViewProvider)
      .where(
        (e) =>
            platformFilters.contains(e.platform) &&
            severityFilters.contains(e.severity),
      )
      .toList();
});

// ---- Error Counts ----

final errorCountProvider = Provider<int>((ref) {
  return ref.watch(filteredErrorEntriesProvider).length;
});

/// Fatal errors and crashes among the errors [errorCountProvider] counts.
final fatalErrorCountProvider = Provider<int>((ref) {
  return ref.watch(filteredErrorEntriesProvider)
      .where((e) => e.severity == ErrorSeverity.fatal || e.severity == ErrorSeverity.crash)
      .length;
});

/// Crashes among the errors [errorCountProvider] counts.
final crashCountProvider = Provider<int>((ref) {
  return ref.watch(filteredErrorEntriesProvider)
      .where((e) => e.severity == ErrorSeverity.crash)
      .length;
});

// ---- Platform-specific counts ----

/// Errors per platform among those the other filters show, counted whether
/// or not the platform is hidden, so its chip never hides errors silently.
final errorPlatformCountsProvider = Provider<Map<ErrorPlatform, int>>((ref) {
  final severities = ref.watch(errorSeverityFilterProvider);
  final entries = [
    for (final e in ref.watch(_errorsInViewProvider))
      if (severities.contains(e.severity)) e,
  ];
  return {
    for (final p in ErrorPlatform.values)
      p: entries.where((e) => e.platform == p).length,
  };
});

/// Errors per severity among those the other filters show, counted whether
/// or not the severity is hidden.
final errorSeverityCountsProvider = Provider<Map<ErrorSeverity, int>>((ref) {
  final platforms = ref.watch(errorFilterProvider);
  final entries = [
    for (final e in ref.watch(_errorsInViewProvider))
      if (platforms.contains(e.platform)) e,
  ];
  return {
    for (final s in ErrorSeverity.values)
      s: entries.where((e) => e.severity == s).length,
  };
});

class ErrorNotifier extends Notifier<List<ErrorEvent>> {
  /// Total errors ever received, including ones dropped by the cap.
  int _totalSeen = 0;
  int get totalSeen => _totalSeen;

  @override
  List<ErrorEvent> build() {
    final handler = ref.watch(wsMessageHandlerProvider);
    final sub = handler.onError.listen((entry) {
      final limit = ref.read(retentionLimitProvider).limit ?? kRetentionSafetyCap;
      state = truncateList([...state, entry], limit);
      _totalSeen++;
    });
    ref.onDispose(() => sub.cancel());
    return [];
  }

  void clear() => state = [];

  void clearDevice(String deviceId) =>
      state = state.where((e) => e.deviceId != deviceId).toList();
}