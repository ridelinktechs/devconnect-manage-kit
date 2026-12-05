import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/retention_provider.dart';
import '../../../core/utils/collections/list_retention.dart';
import '../../../core/utils/collections/retention_capped.dart';
import '../../../models/network/network_entry.dart';
import '../../../server/providers/server_providers.dart';

final networkEntriesProvider =
    NotifierProvider<NetworkNotifier, List<NetworkEntry>>(
        NetworkNotifier.new);

/// Total entries ever received by [NetworkNotifier], including ones
/// dropped by the retention cap. Toolbars consume this so they can
/// surface a "Showing N of M" hint when entries were dropped.
///
/// Watches [networkEntriesProvider] (not just the notifier) so this
/// rebuilds every time a new entry is appended — the notifier's
/// [NetworkNotifier.totalSeen] getter is otherwise non-reactive.
final networkTotalSeenProvider = Provider<int>((ref) {
  ref.watch(networkEntriesProvider); // subscribe to state changes
  return ref.read(networkEntriesProvider.notifier).totalSeen;
});

/// Source-cached list (capped to the user's retention limit) plus the
/// lifetime total (including dropped entries). Toolbars consume this
/// so they can surface a "Showing N of M" hint when entries were
/// dropped by the cap.
final networkDisplayProvider =
    Provider<RetentionCapped<NetworkEntry>>((ref) {
  final all = ref.watch(networkEntriesProvider);
  final limit = ref.watch(retentionLimitProvider.select((p) => p.limit));
  final totalSeen = ref.watch(networkTotalSeenProvider);
  return applyRetentionCap(all, limit, totalSeen: totalSeen);
});

final networkSearchProvider =
    NotifierProvider<_NetworkSearchNotifier, String>(
  _NetworkSearchNotifier.new,
);

class _NetworkSearchNotifier extends Notifier<String> {
  @override
  String build() => '';

  void set(String v) => state = v;
}

final networkMethodFilterProvider =
    NotifierProvider<_NetworkMethodFilterNotifier, String?>(
  _NetworkMethodFilterNotifier.new,
);

class _NetworkMethodFilterNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void set(String? v) => state = v;
}

final networkSourceFilterProvider =
    NotifierProvider<_NetworkSourceFilterNotifier, Set<String>>(
  _NetworkSourceFilterNotifier.new,
);

class _NetworkSourceFilterNotifier extends Notifier<Set<String>> {
  @override
  Set<String> build() => {'app', 'library', 'system'};

  void set(Set<String> v) => state = v;

  void toggle(String key) {
    state = state.contains(key)
        ? state.difference({key})
        : {...state, key};
  }
}

/// Status class filter: 2xx, 3xx, or errors (4xx / 5xx and failed requests).
enum NetworkStatusFilter { success, redirect, error }

final networkStatusFilterProvider =
    NotifierProvider<_NetworkStatusFilterNotifier, NetworkStatusFilter?>(
  _NetworkStatusFilterNotifier.new,
);

class _NetworkStatusFilterNotifier extends Notifier<NetworkStatusFilter?> {
  @override
  NetworkStatusFilter? build() => null;

  void set(NetworkStatusFilter? v) => state = v;
}

bool matchesStatus(NetworkEntry e, NetworkStatusFilter filter) =>
    switch (filter) {
      NetworkStatusFilter.success => e.statusCode >= 200 && e.statusCode < 300,
      NetworkStatusFilter.redirect => e.statusCode >= 300 && e.statusCode < 400,
      NetworkStatusFilter.error => e.statusCode >= 400 || e.error != null,
    };

/// Whether the search also looks inside request and response bodies.
final networkSearchBodiesProvider =
    NotifierProvider<_NetworkSearchBodiesNotifier, bool>(
  _NetworkSearchBodiesNotifier.new,
);

class _NetworkSearchBodiesNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void toggle() => state = !state;
}

/// Entries are immutable, so each one's bodies are stringified at most once.
final _bodyText = Expando<String>();

/// Request and response bodies of [e] as one lowercased string, to search.
String networkBodyText(NetworkEntry e) => _bodyText[e] ??=
    '${_stringify(e.requestBody)}\n${_stringify(e.responseBody)}'.toLowerCase();

String _stringify(Object? body) {
  if (body == null) return '';
  if (body is String) return body;
  try {
    return jsonEncode(body);
  } catch (_) {
    return '$body';
  }
}

/// System URLs to hide by default (connectivity checks, captive portal, etc.)
const _systemUrlPatterns = [
  'generate_204',
  'connectivitycheck',
  'captive.apple.com',
  'msftconnecttest',
  'gstatic.com/generate_204',
  'clients3.google.com',
  'detectportal',
  'nmcheck',
];

bool _isSystemUrl(String url) {
  final lower = url.toLowerCase();
  return _systemUrlPatterns.any((p) => lower.contains(p));
}

/// The HTTP tab's filters; the no-match view drops them one at a time to
/// count what each hides.
typedef NetworkFilters = ({
  String? method,
  Set<String> sources,
  NetworkStatusFilter? status,
  String search,
  bool searchBodies,
});

final networkFiltersProvider = Provider<NetworkFilters>(
  (ref) => (
    method: ref.watch(networkMethodFilterProvider),
    sources: ref.watch(networkSourceFilterProvider),
    status: ref.watch(networkStatusFilterProvider),
    search: ref.watch(networkSearchProvider).toLowerCase(),
    searchBodies: ref.watch(networkSearchBodiesProvider),
  ),
);

/// Whether [e] passes [f]. Connectivity checks show only when searched for.
bool networkPasses(NetworkEntry e, NetworkFilters f) {
  if (f.method != null && e.method.toUpperCase() != f.method) return false;
  if (!f.sources.contains(e.source)) return false;
  if (f.status != null && !matchesStatus(e, f.status!)) return false;
  if (f.search.isEmpty) return !_isSystemUrl(e.url);
  return e.url.toLowerCase().contains(f.search) ||
      (f.searchBodies && networkBodyText(e).contains(f.search));
}

/// The picked device's requests, before the HTTP tab's filters.
final deviceNetworkEntriesProvider = Provider<List<NetworkEntry>>((ref) {
  final entries = ref.watch(networkDisplayProvider).items;
  if (ref.watch(selectedDeviceProvider) == allDevicesValue &&
      ref.watch(hiddenDevicesProvider).isEmpty) {
    return entries;
  }
  final shows = ref.watch(shownDeviceProvider);
  return [
    for (final e in entries)
      if (shows(e.deviceId)) e,
  ];
});

final filteredNetworkEntriesProvider = Provider<List<NetworkEntry>>((ref) {
  final filters = ref.watch(networkFiltersProvider);
  return [
    for (final e in ref.watch(deviceNetworkEntriesProvider))
      if (networkPasses(e, filters)) e,
  ];
});

/// Stores the selected entry ID (not the object — object goes stale on update).
final selectedNetworkIdProvider =
    NotifierProvider<_SelectedNetworkIdNotifier, String?>(
  _SelectedNetworkIdNotifier.new,
);

class _SelectedNetworkIdNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void set(String? v) => state = v;
}

/// Always returns the latest entry object from the list for the selected ID.
final selectedNetworkEntryProvider = Provider<NetworkEntry?>((ref) {
  final id = ref.watch(selectedNetworkIdProvider);
  if (id == null) return null;
  final entries = ref.watch(networkEntriesProvider);
  return entries.where((e) => e.id == id).firstOrNull;
});

/// Check if a response body is a real parsed value (not a blob placeholder).
bool _isBetterBody(dynamic body) {
  if (body == null) return false;
  if (body is Map || body is List) return true;
  if (body is String && !body.startsWith('<blob')) return true;
  return false;
}

/// Merge two duplicate network entries, preferring the one with better data.
NetworkEntry _mergeNetworkEntries(NetworkEntry existing, NetworkEntry incoming) {
  final useExistingBody = _isBetterBody(existing.responseBody);
  final useIncomingBody = _isBetterBody(incoming.responseBody);

  final bestBody = useIncomingBody
      ? incoming.responseBody
      : (useExistingBody ? existing.responseBody : incoming.responseBody);

  final bestRequestBody = _isBetterBody(incoming.requestBody)
      ? incoming.requestBody
      : existing.requestBody;

  final bestStatusCode = incoming.statusCode != 0 ? incoming.statusCode : existing.statusCode;
  final bestError = incoming.error ?? existing.error;
  final bestIsComplete = incoming.isComplete || existing.isComplete;
  final bestEndTime = incoming.endTime ?? existing.endTime;
  final bestDuration = incoming.duration ?? existing.duration;

  final mergedReqHeaders = {...existing.requestHeaders, ...incoming.requestHeaders};
  final mergedResHeaders = {...existing.responseHeaders, ...incoming.responseHeaders};

  return existing.copyWith(
    statusCode: bestStatusCode,
    requestHeaders: mergedReqHeaders,
    responseHeaders: mergedResHeaders,
    requestBody: bestRequestBody,
    responseBody: bestBody,
    endTime: bestEndTime,
    duration: bestDuration,
    error: bestError,
    isComplete: bestIsComplete,
    bodyReplayable: existing.bodyReplayable && incoming.bodyReplayable,
    bodyTruncated: existing.bodyTruncated || incoming.bodyTruncated,
    replayOf: existing.replayOf ?? incoming.replayOf,
  );
}

/// Requests that have been pending (no response) for longer than this
/// are considered stale — usually the client app crashed, the network
/// dropped, or the server never got a complete message. The toolbar
/// surfaces a "Clear stale (N)" button so users can prune them.
const Duration kStaleRequestThreshold = Duration(minutes: 10);

class NetworkNotifier extends Notifier<List<NetworkEntry>> {
  /// Total entries ever received, including ones dropped by the cap.
  /// Used by the toolbar to surface a "Showing N of M" hint when the
  /// cap has trimmed older entries.
  int _totalSeen = 0;
  int get totalSeen => _totalSeen;

  @override
  List<NetworkEntry> build() {
    final handler = ref.watch(wsMessageHandlerProvider);
    final sub = handler.onNetwork.listen((entry) {
      if (entry.method.toUpperCase() == 'OPTIONS') return;
      if (entry.method.toUpperCase() == 'HEAD' && !entry.isComplete) return;
      // Server guarantees unique ids, so a row always represents one
      // logical request — update if seen before, otherwise append.
      final index = state.indexWhere((e) => e.id == entry.id);
      if (index >= 0) {
        final updated = List<NetworkEntry>.from(state);
        // Prefer the richer of the two rows — keeps completed data if
        // we already have a partial one (start → complete round-trip).
        updated[index] = _mergeNetworkEntries(state[index], entry);
        state = updated;
      } else {
        final limit = ref.read(retentionLimitProvider).limit ?? kRetentionSafetyCap;
        state = truncateList([...state, entry], limit);
        _totalSeen++;
      }
    });
    ref.onDispose(() => sub.cancel());
    return [];
  }

  void clear() => state = [];

  void clearDevice(String deviceId) =>
      state = state.where((e) => e.deviceId != deviceId).toList();

  /// Count entries still waiting for a response after the stale threshold.
  /// These usually mean the client crashed before sending a complete, or
  /// the network died mid-flight.
  int countStale({DateTime? now}) {
    final cutoff = (now ?? DateTime.now())
        .subtract(kStaleRequestThreshold)
        .millisecondsSinceEpoch;
    return state.where((e) => !e.isComplete && e.startTime < cutoff).length;
  }

  /// Drop every stale entry. Returns how many rows were removed so the
  /// UI can show a confirmation toast.
  int clearStale({DateTime? now}) {
    final cutoff = (now ?? DateTime.now())
        .subtract(kStaleRequestThreshold)
        .millisecondsSinceEpoch;
    final before = state.length;
    state = state
        .where((e) => e.isComplete || e.startTime >= cutoff)
        .toList(growable: false);
    return before - state.length;
  }
}

/// Live count of stale (unanswered > 10min) network entries. Drives the
/// "Clear stale (N)" button visibility on the network toolbar.
final staleNetworkCountProvider = Provider.autoDispose<int>((ref) {
  final entries = ref.watch(networkEntriesProvider);
  final now = DateTime.now().millisecondsSinceEpoch;
  final threshold = kStaleRequestThreshold.inMilliseconds;
  var stale = 0;
  int? next;
  for (final e in entries) {
    if (e.isComplete) continue;
    final at = e.startTime + threshold;
    if (at < now) {
      stale++;
    } else if (next == null || at < next) {
      next = at;
    }
  }
  // Requests turn stale without new traffic: count again when the next does.
  if (next != null) {
    final timer = Timer(Duration(milliseconds: next - now + 1), ref.invalidateSelf);
    ref.onDispose(timer.cancel);
  }
  return stale;
});