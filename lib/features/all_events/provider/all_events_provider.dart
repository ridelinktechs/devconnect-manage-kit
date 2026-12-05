import 'package:collection/collection.dart' show lowerBound;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

import '../../../core/providers/retention_provider.dart';
import '../../../core/providers/tab_visibility_provider.dart';
import '../../../core/utils/format/duration_format.dart';
import '../../../core/utils/format/log_message_summary.dart';
import '../../../core/utils/network/network_url_utils.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../../models/display/display_entry.dart';
import '../../../models/log/error_event.dart';
import '../../../models/log/log_entry.dart';
import '../../../models/network/network_entry.dart';
import '../../../models/state/state_change.dart';
import '../../../models/storage/storage_entry.dart';
import '../../../server/providers/server_providers.dart';
import '../../console/provider/console_providers.dart';
import '../../display/provider/display_providers.dart';
import '../../error_inspector/provider/error_providers.dart';
import '../../network_inspector/provider/network_providers.dart';
import '../../state_inspector/provider/state_providers.dart';
import '../../storage_viewer/provider/storage_providers.dart';

enum EventType { log, network, state, storage, display, asyncOp, error }

class UnifiedEvent {
  final EventType type;
  final String id;
  final String deviceId;
  final String platform;
  final int timestamp;
  final String title;
  final String subtitle;
  final String level;
  final dynamic rawData;

  UnifiedEvent({
    required this.type,
    required this.id,
    required this.deviceId,
    this.platform = '',
    required this.timestamp,
    required this.title,
    required this.subtitle,
    this.level = 'info',
    this.rawData,
  });
}

/// [e]'s subtitle in [loc]'s language; [UnifiedEvent.subtitle] keeps the
/// English that search matches.
String eventSubtitle(S loc, UnifiedEvent e) => switch (e.rawData) {
      StateChange sc =>
        '${sc.stateManagerType} - ${loc.changeCount(sc.diff.length)}',
      DisplayEntry(preview: null) => loc.eventsCustomDisplay,
      _ => e.subtitle,
    };

/// System URLs that should be filtered out (connectivity checks, etc.)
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

/// Every shown event, oldest first; events with the same timestamp keep
/// the order they arrived in. Follows its sources step by step: a new
/// event is appended, or inserted in place when an older one arrives late,
/// instead of the whole list being rebuilt and re-sorted on every change.
final allEventsProvider =
    NotifierProvider<AllEventsNotifier, List<UnifiedEvent>>(
  AllEventsNotifier.new,
);

class AllEventsNotifier extends Notifier<List<UnifiedEvent>> {
  /// When each event was first seen, by id: breaks timestamp ties.
  final _arrival = <String, int>{};
  int _arrived = 0;

  @override
  List<UnifiedEvent> build() {
    final tabs = ref.watch(tabVisibilityProvider);
    final events = [
      if (tabs.contains(TabKey.console))
        ..._follow(consoleEntriesProvider, _logEvent),
      if (tabs.contains(TabKey.network))
        ..._follow(networkEntriesProvider, _networkEvent),
      if (tabs.contains(TabKey.state))
        ..._follow(stateChangesProvider, _stateEvent),
      if (tabs.contains(TabKey.storage))
        ..._follow(storageEntriesProvider, _storageEvent),
      ..._follow(displayEntriesProvider, _displayEvent),
      ..._follow(asyncOperationEntriesProvider, _asyncOpEvent),
      if (tabs.contains(TabKey.error))
        ..._follow(errorEntriesProvider, _errorEvent),
    ];
    final known = Map.of(_arrival);
    _arrival.clear();
    for (final e in events) {
      _arrival[e.id] = known[e.id] ?? _arrived++;
    }
    return events..sort(_compare);
  }

  /// [source]'s events now; its later changes are merged in as they come.
  List<UnifiedEvent> _follow<T>(
    ProviderListenable<List<T>> source,
    UnifiedEvent? Function(T) toEvent,
  ) {
    var seen = ref.read(source);
    ref.listen<List<T>>(source, (_, next) {
      final previous = seen;
      seen = next;
      _merge(previous, next, toEvent);
    });
    return [for (final e in seen) ?toEvent(e)];
  }

  /// Applies a source's change from [previous] to [next].
  void _merge<T>(
    List<T> previous,
    List<T> next,
    UnifiedEvent? Function(T) toEvent,
  ) {
    var appended = previous.length <= next.length;
    for (var i = 0; appended && i < previous.length; i++) {
      appended = identical(previous[i], next[i]);
    }
    if (appended) {
      final added = [
        for (var i = previous.length; i < next.length; i++) ?toEvent(next[i]),
      ];
      if (added.isNotEmpty) state = _insert([...state], added);
      return;
    }
    // A trim, an update or a clear: drop the events whose entries left,
    // then insert the new ones (an updated entry keeps its arrival).
    final before = Set<Object?>.identity()..addAll(previous);
    final after = Set<Object?>.identity()..addAll(next);
    final added = [
      for (final e in next)
        if (!before.contains(e)) ?toEvent(e),
    ];
    final addedIds = {for (final e in added) e.id};
    final kept = <UnifiedEvent>[];
    for (final e in state) {
      if (!before.contains(e.rawData) || after.contains(e.rawData)) {
        kept.add(e);
      } else if (!addedIds.contains(e.id)) {
        _arrival.remove(e.id);
      }
    }
    state = _insert(kept, added);
  }

  /// [events] (sorted, ours to change) with [added] put in order.
  List<UnifiedEvent> _insert(
    List<UnifiedEvent> events,
    List<UnifiedEvent> added,
  ) {
    for (final e in added) {
      _arrival[e.id] ??= _arrived++;
    }
    if (added.length > 64) return events..addAll(added)..sort(_compare);
    for (final e in added) {
      if (events.isEmpty || _compare(events.last, e) <= 0) {
        events.add(e);
      } else {
        events.insert(lowerBound(events, e, compare: _compare), e);
      }
    }
    return events;
  }

  int _compare(UnifiedEvent a, UnifiedEvent b) {
    final byTime = a.timestamp.compareTo(b.timestamp);
    if (byTime != 0) return byTime;
    return (_arrival[a.id] ?? 0).compareTo(_arrival[b.id] ?? 0);
  }
}

UnifiedEvent _logEvent(LogEntry log) => UnifiedEvent(
      type: EventType.log,
      id: log.id,
      deviceId: log.deviceId,
      timestamp: log.timestamp,
      // Summarize JSON object/array messages so the event row shows
      // "Object {3 keys: foo, bar}" instead of just "{" (truncated from
      // a pretty-printed payload by the row's maxLines: 1).
      title: summarizeLogMessage(log.message),
      subtitle: log.tag ?? 'log',
      level: log.level.name,
      rawData: log,
    );

UnifiedEvent? _networkEvent(NetworkEntry req) => _isSystemUrl(req.url)
    ? null
    : UnifiedEvent(
        type: EventType.network,
        id: req.id,
        deviceId: req.deviceId,
        timestamp: req.startTime,
        title: _networkTitle(req),
        subtitle: req.isComplete
            ? '${req.statusCode} - ${formatDuration(req.duration ?? 0)}'
            : 'in progress',
        level: req.isComplete
            ? (req.statusCode <= 0 || req.statusCode >= 400 ? 'error' : 'info')
            : 'debug',
        rawData: req,
      );

UnifiedEvent _stateEvent(StateChange sc) => UnifiedEvent(
      type: EventType.state,
      id: sc.id,
      deviceId: sc.deviceId,
      timestamp: sc.timestamp,
      title: sc.actionName,
      subtitle: '${sc.stateManagerType} - ${sc.diff.length} changes',
      level: 'info',
      rawData: sc,
    );

UnifiedEvent _storageEvent(StorageEntry st) => UnifiedEvent(
      type: EventType.storage,
      id: st.id,
      deviceId: st.deviceId,
      timestamp: st.timestamp,
      title: '${st.operation.toUpperCase()} ${st.key}',
      subtitle: st.storageType.name,
      level: st.operation == 'delete' ? 'warn' : 'info',
      rawData: st,
    );

UnifiedEvent _displayEvent(DisplayEntry d) => UnifiedEvent(
      type: EventType.display,
      id: d.id,
      deviceId: d.deviceId,
      timestamp: d.timestamp,
      title: d.name,
      subtitle: d.preview ?? 'custom display',
      level: 'info',
      rawData: d,
    );

UnifiedEvent _asyncOpEvent(AsyncOperationEntry op) => UnifiedEvent(
      type: EventType.asyncOp,
      id: op.id,
      deviceId: op.deviceId,
      timestamp: op.timestamp,
      title: op.description,
      subtitle:
          '${op.operationType.name} - ${op.status.name}${op.duration != null ? ' (${formatDuration(op.duration!)})' : ''}',
      level: op.status == AsyncOperationStatus.reject ? 'error' : 'info',
      rawData: op,
    );

UnifiedEvent _errorEvent(ErrorEvent err) => UnifiedEvent(
      type: EventType.error,
      id: err.id,
      deviceId: err.deviceId,
      platform: err.platform.name,
      timestamp: err.timestamp,
      title: err.message,
      subtitle: '${err.source ?? err.platform.name} - ${err.deviceInfo ?? ''}',
      level: switch (err.severity) {
        ErrorSeverity.fatal => 'error',
        ErrorSeverity.crash => 'error',
        ErrorSeverity.error => 'error',
        ErrorSeverity.warning => 'warn',
        ErrorSeverity.info => 'info',
      },
      rawData: err,
    );

final allEventsSearchProvider =
    NotifierProvider<_AllEventsSearchNotifier, String>(
  _AllEventsSearchNotifier.new,
);

class _AllEventsSearchNotifier extends Notifier<String> {
  @override
  String build() => '';

  void set(String v) => state = v;
}

final allEventsFilterProvider =
    NotifierProvider<_AllEventsFilterNotifier, Set<EventType>>(
  _AllEventsFilterNotifier.new,
);

class _AllEventsFilterNotifier extends Notifier<Set<EventType>> {
  @override
  Set<EventType> build() => EventType.values.toSet();

  void set(Set<EventType> v) => state = v;

  void toggle(EventType type) {
    state = state.contains(type)
        ? state.difference({type})
        : {...state, type};
  }
}

/// When true, only events whose `level == 'error'` are shown — independent
/// of the per-type filter chips. Default false so users see everything by
/// default and can opt in.
final allEventsErrorsOnlyProvider =
    NotifierProvider<_AllEventsErrorsOnlyNotifier, bool>(
  _AllEventsErrorsOnlyNotifier.new,
);

class _AllEventsErrorsOnlyNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool v) => state = v;
  void toggle() => state = !state;
}

enum SortOrder { newestFirst, oldestFirst }

final allEventsSortOrderProvider =
    NotifierProvider<_AllEventsSortOrderNotifier, SortOrder>(
  _AllEventsSortOrderNotifier.new,
);

class _AllEventsSortOrderNotifier extends Notifier<SortOrder> {
  @override
  SortOrder build() => SortOrder.oldestFirst;

  void set(SortOrder v) => state = v;
}

/// Whether to show system/connectivity check URLs
final showSystemUrlsProvider =
    NotifierProvider<_ShowSystemUrlsNotifier, bool>(
  _ShowSystemUrlsNotifier.new,
);

class _ShowSystemUrlsNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool v) => state = v;
}

/// Result of filtering All Events. [items] is the (possibly trimmed)
/// list shown in the page; [total] is the count BEFORE the display
/// trim — used by the header to render "Showing N of M" hints when
/// the cap is active.
class FilteredAllEventsResult {
  final List<UnifiedEvent> items;
  final int total;

  const FilteredAllEventsResult({required this.items, required this.total});
}

final filteredAllEventsProvider =
    Provider<FilteredAllEventsResult>((ref) {
  final events = ref.watch(allEventsProvider);
  final search = ref.watch(allEventsSearchProvider).toLowerCase();
  final filters = ref.watch(allEventsFilterProvider);
  final errorsOnly = ref.watch(allEventsErrorsOnlyProvider);
  final selectedDevice = ref.watch(selectedDeviceProvider);
  final shows = ref.watch(shownDeviceProvider);
  final displayLimit =
      ref.watch(allEventsDisplayLimitProvider.select((p) => p.limit));

  final filtered = events.where((e) {
    if (selectedDevice == null) return false;
    if (!shows(e.deviceId)) return false;
    if (!filters.contains(e.type)) return false;
    if (errorsOnly && e.level != 'error') return false;
    if (search.isNotEmpty) {
      return e.title.toLowerCase().contains(search) ||
          e.subtitle.toLowerCase().contains(search);
    }
    return true;
  }).toList();

  // View-only cap — keeps the most recent N entries. Source providers
  // are untouched, so toggling the setting back to Unlimited restores
  // every entry. `total` stays at the pre-trim count so the header can
  // surface the "Showing N of M" hint.
  if (displayLimit != null && filtered.length > displayLimit) {
    return FilteredAllEventsResult(
      items: filtered.sublist(filtered.length - displayLimit),
      total: filtered.length,
    );
  }
  return FilteredAllEventsResult(
    items: filtered,
    total: filtered.length,
  );
});

String _shortenUrl(String url) {
  if (isMalformedNetworkUrl(url)) return '<unknown url>';
  try {
    final uri = Uri.parse(url);
    if (uri.path.isNotEmpty) return uri.path;
    if (uri.host.isNotEmpty) return uri.host;
    return url;
  } catch (_) {
    return url;
  }
}

String _networkTitle(NetworkEntry req) {
  if (req.serviceAction != null) {
    final path = Uri.tryParse(req.url)?.path ?? '';
    if (path.isEmpty || path == '/') return '${req.method} ${req.serviceAction}';
  }
  return '${req.method} ${_shortenUrl(req.url)}';
}
