import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/retention_provider.dart';
import '../../../core/utils/collections/list_retention.dart';
import '../../../core/utils/collections/retention_capped.dart';
import '../../../models/display/display_entry.dart';
import '../../../server/providers/server_providers.dart';

// ---- Display Entries ----

final displayEntriesProvider =
    NotifierProvider<DisplayEntriesNotifier, List<DisplayEntry>>(
        DisplayEntriesNotifier.new);

/// Total display entries ever received by [DisplayEntriesNotifier],
/// including ones dropped by the retention cap.
///
/// Watches [displayEntriesProvider] (not just the notifier) so this
/// rebuilds every time a new entry is appended — the notifier's
/// [DisplayEntriesNotifier.totalSeen] getter is otherwise non-reactive.
final displayTotalSeenProvider = Provider<int>((ref) {
  ref.watch(displayEntriesProvider); // subscribe to state changes
  return ref.read(displayEntriesProvider.notifier).totalSeen;
});

/// Source-cached list (capped to the user's retention limit) plus the
/// lifetime total (including dropped entries).
final displayDisplayProvider =
    Provider<RetentionCapped<DisplayEntry>>((ref) {
  final all = ref.watch(displayEntriesProvider);
  final limit = ref.watch(retentionLimitProvider.select((p) => p.limit));
  final totalSeen = ref.watch(displayTotalSeenProvider);
  return applyRetentionCap(all, limit, totalSeen: totalSeen);
});

class DisplayEntriesNotifier extends Notifier<List<DisplayEntry>> {
  /// Total display entries ever received, including ones dropped by the cap.
  int _totalSeen = 0;
  int get totalSeen => _totalSeen;

  @override
  List<DisplayEntry> build() {
    final handler = ref.watch(wsMessageHandlerProvider);
    final sub = handler.onDisplay.listen(_add);
    ref.onDispose(() => sub.cancel());
    return [];
  }

  void _add(DisplayEntry entry) {
    final limit = ref.read(retentionLimitProvider).limit ?? kRetentionSafetyCap;
    state = truncateList([...state, entry], limit);
    _totalSeen++;
  }

  void clear() => state = [];

  void clearDevice(String deviceId) =>
      state = state.where((e) => e.deviceId != deviceId).toList();
}

// ---- Async Operation Entries ----

final asyncOperationEntriesProvider =
    NotifierProvider<AsyncOpEntriesNotifier, List<AsyncOperationEntry>>(
        AsyncOpEntriesNotifier.new);

/// Total async-op entries ever received by [AsyncOpEntriesNotifier],
/// including ones dropped by the retention cap.
///
/// Watches [asyncOperationEntriesProvider] (not just the notifier) so this
/// rebuilds every time a new entry is appended — the notifier's
/// [AsyncOpEntriesNotifier.totalSeen] getter is otherwise non-reactive.
final asyncOpTotalSeenProvider = Provider<int>((ref) {
  ref.watch(asyncOperationEntriesProvider); // subscribe to state changes
  return ref.read(asyncOperationEntriesProvider.notifier).totalSeen;
});

/// Source-cached list (capped to the user's retention limit) plus the
/// lifetime total (including dropped entries).
final asyncOpDisplayProvider =
    Provider<RetentionCapped<AsyncOperationEntry>>((ref) {
  final all = ref.watch(asyncOperationEntriesProvider);
  final limit = ref.watch(retentionLimitProvider.select((p) => p.limit));
  final totalSeen = ref.watch(asyncOpTotalSeenProvider);
  return applyRetentionCap(all, limit, totalSeen: totalSeen);
});

/// Async ops have a "drop resolved/rejected first" rule — the user cares
/// more about pending `start` rows (they're waiting on them) than
/// historical `resolve`/`reject` rows. The drop happens before the
/// straight FIFO trim so cap pressure never kills an in-flight op.
class AsyncOpEntriesNotifier extends Notifier<List<AsyncOperationEntry>> {
  /// Total async-op entries ever received, including ones dropped by the cap.
  int _totalSeen = 0;
  int get totalSeen => _totalSeen;

  @override
  List<AsyncOperationEntry> build() {
    final handler = ref.watch(wsMessageHandlerProvider);
    final sub = handler.onAsyncOperation.listen(_add);
    ref.onDispose(() => sub.cancel());
    return [];
  }

  void _add(AsyncOperationEntry entry) {
    final limit = ref.read(retentionLimitProvider).limit ?? kRetentionSafetyCap;
    state = truncateList(
      [...state, entry],
      limit,
      // `start` is the "pending" state — keep these in preference to
      // completed (resolve) or failed (reject) entries when trimming.
      shouldDrop: (e) => e.status != AsyncOperationStatus.start,
    );
    _totalSeen++;
  }

  void clear() => state = [];

  void clearDevice(String deviceId) =>
      state = state.where((e) => e.deviceId != deviceId).toList();
}
// ---- What the Display and Async pages list ----

/// Whether an entry from [deviceId] shows for the bottom bar's [selected].
bool _onDevice(String deviceId, String? selected) =>
    selected == allDevicesValue || deviceId == selected;

class _SearchNotifier extends Notifier<String> {
  @override
  String build() => '';

  void set(String v) => state = v;
}

final displaySearchProvider = NotifierProvider<_SearchNotifier, String>(
  _SearchNotifier.new,
);

final asyncOpSearchProvider = NotifierProvider<_SearchNotifier, String>(
  _SearchNotifier.new,
);

/// The selected device's display entries, before the search.
final deviceDisplayEntriesProvider = Provider<List<DisplayEntry>>((ref) {
  final selected = ref.watch(selectedDeviceProvider);
  return [
    for (final e in ref.watch(displayDisplayProvider).items)
      if (_onDevice(e.deviceId, selected)) e,
  ];
});

/// The display entries the page lists: the device's, matching the search
/// by name or preview.
final filteredDisplayEntriesProvider = Provider<List<DisplayEntry>>((ref) {
  final entries = ref.watch(deviceDisplayEntriesProvider);
  final query = ref.watch(displaySearchProvider).trim().toLowerCase();
  if (query.isEmpty) return entries;
  return [
    for (final e in entries)
      if (e.name.toLowerCase().contains(query) ||
          (e.preview?.toLowerCase().contains(query) ?? false))
        e,
  ];
});

/// The selected device's async operations, before the search.
final deviceAsyncOpEntriesProvider = Provider<List<AsyncOperationEntry>>((
  ref,
) {
  final selected = ref.watch(selectedDeviceProvider);
  return [
    for (final e in ref.watch(asyncOpDisplayProvider).items)
      if (_onDevice(e.deviceId, selected)) e,
  ];
});

/// The async operations the page lists: the device's, matching the search
/// by description, saga, type or status.
final filteredAsyncOpEntriesProvider = Provider<List<AsyncOperationEntry>>((
  ref,
) {
  final entries = ref.watch(deviceAsyncOpEntriesProvider);
  final query = ref.watch(asyncOpSearchProvider).trim().toLowerCase();
  if (query.isEmpty) return entries;
  return [
    for (final e in entries)
      if ([
        e.description,
        e.sagaName ?? '',
        e.operationType.name,
        e.status.name,
      ].any((text) => text.toLowerCase().contains(query)))
        e,
  ];
});
