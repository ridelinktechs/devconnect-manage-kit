import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/preferences/app_preferences.dart';
import '../../../core/providers/retention_provider.dart';
import '../../../core/utils/collections/list_retention.dart';
import '../../../core/utils/collections/retention_capped.dart';
import '../../../models/round/mock_entry.dart';
import '../../../models/round/protocol_entry.dart';
import '../../../server/providers/server_providers.dart';
import '../../../server/ws_message_handler.dart';
import '../../network_inspector/provider/network_providers.dart';

// =============================================================
// Round 3 — protocol inspectors (GraphQL, WebSocket, gRPC)
// =============================================================

final graphqlEntriesProvider =
    NotifierProvider<GraphqlEntriesNotifier, List<GraphqlEntry>>(
        GraphqlEntriesNotifier.new);

final graphqlDisplayProvider = Provider<RetentionCapped<GraphqlEntry>>((ref) {
  final all = ref.watch(graphqlEntriesProvider);
  final limit = ref.watch(retentionLimitProvider.select((p) => p.limit));
  return applyRetentionCap(all, limit);
});

final selectedGraphqlIdProvider =
    NotifierProvider<_SelectedGraphqlIdNotifier, String?>(
  _SelectedGraphqlIdNotifier.new,
);

class _SelectedGraphqlIdNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void set(String? v) => state = v;
}

final selectedGraphqlProvider = Provider<GraphqlEntry?>((ref) {
  final id = ref.watch(selectedGraphqlIdProvider);
  if (id == null) return null;
  final entries = ref.watch(graphqlEntriesProvider);
  return entries.where((e) => e.id == id).firstOrNull;
});

class GraphqlEntriesNotifier extends Notifier<List<GraphqlEntry>> {
  @override
  List<GraphqlEntry> build() {
    final handler = ref.watch(wsMessageHandlerProvider);
    final sub = handler.onGraphql.listen((entry) {
      // The response half lands on its operation's row.
      final i = state.lastIndexWhere((e) => e.id == entry.id);
      if (i >= 0) {
        state = [...state]..[i] = mergeGraphql(state[i], entry);
        return;
      }
      final limit = ref.read(retentionLimitProvider).limit ?? kRetentionSafetyCap;
      state = truncateList([...state, entry], limit);
    });
    ref.onDispose(() => sub.cancel());
    return [];
  }

  void clear() => state = [];

  void clearDevice(String deviceId) =>
      state = state.where((e) => e.deviceId != deviceId).toList();
}

final websocketEntriesProvider = NotifierProvider<
    WebsocketEntriesNotifier, List<WebsocketFrameEntry>>(
        WebsocketEntriesNotifier.new);

final websocketDisplayProvider =
    Provider<RetentionCapped<WebsocketFrameEntry>>((ref) {
  final all = ref.watch(websocketEntriesProvider);
  final limit = ref.watch(retentionLimitProvider.select((p) => p.limit));
  return applyRetentionCap(all, limit);
});

final selectedWebsocketIdProvider =
    NotifierProvider<_SelectedWebsocketIdNotifier, String?>(
  _SelectedWebsocketIdNotifier.new,
);

class _SelectedWebsocketIdNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void set(String? v) => state = v;
}

final selectedWebsocketProvider = Provider<WebsocketFrameEntry?>((ref) {
  final id = ref.watch(selectedWebsocketIdProvider);
  if (id == null) return null;
  final entries = ref.watch(websocketEntriesProvider);
  return entries.where((e) => e.id == id).firstOrNull;
});

class WebsocketEntriesNotifier extends Notifier<List<WebsocketFrameEntry>> {
  @override
  List<WebsocketFrameEntry> build() {
    final handler = ref.watch(wsMessageHandlerProvider);
    final sub = handler.onWebsocket.listen((entry) {
      final limit = ref.read(retentionLimitProvider).limit ?? kRetentionSafetyCap;
      state = truncateList([...state, entry], limit);
    });
    ref.onDispose(() => sub.cancel());
    return [];
  }

  void clear() => state = [];

  void clearDevice(String deviceId) =>
      state = state.where((e) => e.deviceId != deviceId).toList();
}

final grpcEntriesProvider =
    NotifierProvider<GrpcEntriesNotifier, List<GrpcCallEntry>>(
        GrpcEntriesNotifier.new);

final grpcDisplayProvider = Provider<RetentionCapped<GrpcCallEntry>>((ref) {
  final all = ref.watch(grpcEntriesProvider);
  final limit = ref.watch(retentionLimitProvider.select((p) => p.limit));
  return applyRetentionCap(all, limit);
});

final selectedGrpcIdProvider =
    NotifierProvider<_SelectedGrpcIdNotifier, String?>(
  _SelectedGrpcIdNotifier.new,
);

class _SelectedGrpcIdNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void set(String? v) => state = v;
}

final selectedGrpcProvider = Provider<GrpcCallEntry?>((ref) {
  final id = ref.watch(selectedGrpcIdProvider);
  if (id == null) return null;
  final entries = ref.watch(grpcEntriesProvider);
  return entries.where((e) => e.id == id).firstOrNull;
});

class GrpcEntriesNotifier extends Notifier<List<GrpcCallEntry>> {
  @override
  List<GrpcCallEntry> build() {
    final handler = ref.watch(wsMessageHandlerProvider);
    final sub = handler.onGrpc.listen((entry) {
      // The end half lands on its start's row.
      final i = state.lastIndexWhere((e) => e.id == entry.id);
      if (i >= 0) {
        state = [...state]..[i] = mergeGrpc(state[i], entry);
        return;
      }
      final limit = ref.read(retentionLimitProvider).limit ?? kRetentionSafetyCap;
      state = truncateList([...state, entry], limit);
    });
    ref.onDispose(() => sub.cancel());
    return [];
  }

  void clear() => state = [];

  void clearDevice(String deviceId) =>
      state = state.where((e) => e.deviceId != deviceId).toList();
}

// =============================================================
// Round 4 — mock audit (read-only audit log on the desktop)
// =============================================================

final mockAuditEntriesProvider =
    NotifierProvider<MockAuditEntriesNotifier, List<MockedRequestEntry>>(
        MockAuditEntriesNotifier.new);

final mockAuditDisplayProvider =
    Provider<RetentionCapped<MockedRequestEntry>>((ref) {
  final all = ref.watch(mockAuditEntriesProvider);
  final limit = ref.watch(retentionLimitProvider.select((p) => p.limit));
  return applyRetentionCap(all, limit);
});

class MockAuditEntriesNotifier extends Notifier<List<MockedRequestEntry>> {
  @override
  List<MockedRequestEntry> build() {
    final handler = ref.watch(wsMessageHandlerProvider);
    final sub = handler.onMockAudit.listen((entry) {
      final enriched = _enrich(entry);
      final limit = ref.read(retentionLimitProvider).limit ?? kRetentionSafetyCap;
      state = truncateList([...state, enriched], limit);
    });
    ref.onDispose(() => sub.cancel());
    return [];
  }

  void clear() => state = [];

  void clearDevice(String deviceId) =>
      state = state.where((e) => e.deviceId != deviceId).toList();

  /// Adds the rule's name, and its method / URL pattern when the SDK
  /// didn't send the request's real ones (older SDKs only ship `ruleId`
  /// and `status`).
  MockedRequestEntry _enrich(MockedRequestEntry entry) {
    if (entry.matchedRuleId.isEmpty) return entry;
    final rule = ref
        .read(mockRulesProvider)
        .where((r) => r.id == entry.matchedRuleId)
        .firstOrNull;
    if (rule == null) return entry;
    final delay = rule.metadata?['delayMs'];
    return entry.withRule(
      name: rule.name,
      method: rule.method,
      pattern: rule.urlPattern,
      delayMs: delay is num ? delay.toInt() : null,
    );
  }
}

final selectedMockAuditIdProvider =
    NotifierProvider<_SelectedMockAuditIdNotifier, String?>(
      _SelectedMockAuditIdNotifier.new,
    );

class _SelectedMockAuditIdNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void set(String? v) => state = v;
}

// =============================================================
// Round 4 — mock rule store (the rules the desktop edits and pushes
// down to the SDK). Saved in the preferences under `mockRules`, so the
// rules survive restarts.
// =============================================================

class MockRulesNotifier extends Notifier<List<MockRule>> {
  static const _key = 'mockRules';

  @override
  List<MockRule> build() {
    listenSelf((previous, rules) {
      if (previous != null) {
        AppPreferences().set(_key, [for (final r in rules) r.toJson()]);
      }
    });
    return [
      for (final json in AppPreferences().get<List>(_key) ?? const [])
        ?_savedRule(json),
    ];
  }

  /// A saved rule, or null when it no longer reads as one.
  static MockRule? _savedRule(Object? json) {
    if (json is! Map) return null;
    try {
      return MockRule.fromJson(json.cast<String, dynamic>());
    } catch (_) {
      return null;
    }
  }

  void add(MockRule rule) {
    state = [...state, rule];
  }

  void update(MockRule rule) {
    state = [
      for (final r in state)
        if (r.id == rule.id) rule else r,
    ];
  }

  void toggle(String ruleId, bool enabled) {
    state = [
      for (final r in state)
        if (r.id == ruleId) r.copyWith(enabled: enabled, updatedAt: DateTime.now().millisecondsSinceEpoch) else r,
    ];
  }

  void remove(String ruleId) {
    state = state.where((r) => r.id != ruleId).toList();
  }

  void clear() => state = [];

  void replaceAll(List<MockRule> rules) {
    state = rules;
  }
}

final mockRulesProvider =
    NotifierProvider<MockRulesNotifier, List<MockRule>>(
        MockRulesNotifier.new);

/// The devices that were sent the mock rules, kept in step with the list:
/// it's re-sent whole whenever it changes (toggle, edit, delete — every
/// SDK replaces its rules with what it gets) and when such a device
/// reconnects (the SDKs keep rules in memory only). Each maps to how it
/// answered the last send, null while that send waits.
final mockRulesSyncProvider =
    NotifierProvider<MockRulesSyncNotifier, Map<String, CommandResult?>>(
        MockRulesSyncNotifier.new);

class MockRulesSyncNotifier extends Notifier<Map<String, CommandResult?>> {
  /// The last send to each device: only its answer counts.
  final _last = <String, Future<CommandResult>>{};

  @override
  Map<String, CommandResult?> build() {
    final handler = ref.watch(wsMessageHandlerProvider);
    final sub = handler.onDeviceConnected.listen((device) {
      if (state.containsKey(device.deviceId)) {
        _send(device.deviceId, ref.read(mockRulesProvider));
      }
    });
    ref.onDispose(sub.cancel);
    ref.listen(mockRulesProvider, (_, rules) {
      for (final deviceId in state.keys) {
        _send(deviceId, rules);
      }
    });
    return const {};
  }

  Future<CommandResult> _send(String deviceId, List<MockRule> rules) {
    final sent = ref
        .read(wsMessageHandlerProvider)
        .installMockRules(deviceId, rules);
    _last[deviceId] = sent;
    state = {...state, deviceId: null};
    sent.then((result) {
      if (ref.mounted &&
          identical(_last[deviceId], sent) &&
          state.containsKey(deviceId)) {
        state = {...state, deviceId: result};
      }
    });
    return sent;
  }

  /// Sends [deviceId] the whole list and keeps it in step from now on.
  Future<CommandResult> push(String deviceId) =>
      _send(deviceId, ref.read(mockRulesProvider));

  /// Empties [deviceId]'s rules and stops keeping it in step.
  Future<CommandResult> clear(String deviceId) {
    state = {...state}..remove(deviceId);
    _last.remove(deviceId);
    return ref.read(wsMessageHandlerProvider).clearMockRules(deviceId);
  }
}

/// Whether the Mock Server's open editor holds unsaved changes: picking
/// another rule from elsewhere would drop them.
final mockEditorDirtyProvider = Provider<ValueNotifier<bool>>((ref) {
  final dirty = ValueNotifier(false);
  ref.onDispose(dirty.dispose);
  return dirty;
});

final selectedMockRuleIdProvider =
    NotifierProvider<_SelectedMockRuleIdNotifier, String?>(
  _SelectedMockRuleIdNotifier.new,
);

class _SelectedMockRuleIdNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void set(String? v) => state = v;
}

final selectedMockRuleProvider = Provider<MockRule?>((ref) {
  final id = ref.watch(selectedMockRuleIdProvider);
  if (id == null) return null;
  final rules = ref.watch(mockRulesProvider);
  return rules.where((r) => r.id == id).firstOrNull;
});

// =============================================================
// What the Network page's tabs show: the picked device's entries that
// match the page's search box.
// =============================================================

/// Whether an entry from [deviceId] shows while [selected] is picked in
/// the bottom bar (null: none, [allDevicesValue]: every device).
bool shownForDevice(String deviceId, String? selected) =>
    selected != null && (selected == allDevicesValue || deviceId == selected);

/// [items] of the picked device, and those of them [matches] the search
/// box's lowercase query.
({List<T> device, List<T> shown}) _forPage<T>(
  Ref ref,
  List<T> items,
  String Function(T) deviceOf,
  bool Function(T, String) matches,
) {
  final selected = ref.watch(selectedDeviceProvider);
  final query = ref.watch(networkSearchProvider).toLowerCase();
  final device = [
    for (final e in items)
      if (shownForDevice(deviceOf(e), selected)) e,
  ];
  return (
    device: device,
    shown: query.isEmpty
        ? device
        : [
            for (final e in device)
              if (matches(e, query)) e,
          ],
  );
}

final graphqlPageProvider =
    Provider<({List<GraphqlEntry> device, List<GraphqlEntry> shown})>(
      (ref) => _forPage(
        ref,
        ref.watch(graphqlDisplayProvider).items,
        (e) => e.deviceId,
        (e, q) => '${e.operation} ${e.type}'.toLowerCase().contains(q),
      ),
    );

final websocketPageProvider =
    Provider<
      ({List<WebsocketFrameEntry> device, List<WebsocketFrameEntry> shown})
    >(
      (ref) => _forPage(
        ref,
        ref.watch(websocketDisplayProvider).items,
        (e) => e.deviceId,
        (e, q) =>
            e.url.toLowerCase().contains(q) ||
            e.payload.toLowerCase().contains(q),
      ),
    );

final grpcPageProvider =
    Provider<({List<GrpcCallEntry> device, List<GrpcCallEntry> shown})>(
      (ref) => _forPage(
        ref,
        ref.watch(grpcDisplayProvider).items,
        (e) => e.deviceId,
        (e, q) => '${e.service}/${e.method}'.toLowerCase().contains(q),
      ),
    );

final mockAuditPageProvider =
    Provider<
      ({List<MockedRequestEntry> device, List<MockedRequestEntry> shown})
    >(
      (ref) => _forPage(
        ref,
        ref.watch(mockAuditDisplayProvider).items,
        (e) => e.deviceId,
        (e, q) => '${e.method} ${e.url} ${e.matchedRuleName}'
            .toLowerCase()
            .contains(q),
      ),
    );

/// The desktop's view of the currently-selected device, as an
/// action-target for the round 4 / round 5 Server→Client commands.
final roundActionTargetProvider = Provider<String?>((ref) {
  final selected = ref.watch(selectedDeviceProvider);
  if (selected == null || selected == allDevicesValue) return null;
  return selected;
});


/// One GraphQL operation from its two halves, which may arrive in either
/// order: the request's name, type, variables and start time; the latest
/// response's result.
GraphqlEntry mergeGraphql(GraphqlEntry old, GraphqlEntry next) {
  final request = next.isComplete ? old : next;
  final result = next.isComplete ? next : old;
  return GraphqlEntry(
    id: old.id,
    deviceId: old.deviceId,
    operation: request.operation,
    type: request.type,
    variables:
        request.variables.isNotEmpty ? request.variables : result.variables,
    isComplete: result.isComplete,
    latencyMs: result.latencyMs,
    cacheHit: result.cacheHit,
    data: result.data,
    errors: result.errors,
    error: result.error,
    timestamp: request.timestamp,
    metadata: request.metadata == null && result.metadata == null
        ? null
        : {...?request.metadata, ...?result.metadata},
  );
}

/// One gRPC call from its start and end events, in either order; a
/// finished call never goes back to pending.
GrpcCallEntry mergeGrpc(GrpcCallEntry old, GrpcCallEntry next) {
  final end = next.status != null ? next : old;
  final start = identical(end, next) ? old : next;
  return GrpcCallEntry(
    id: old.id,
    deviceId: old.deviceId,
    service: start.service.isNotEmpty ? start.service : end.service,
    method: start.method.isNotEmpty ? start.method : end.method,
    request: start.request.isNotEmpty ? start.request : end.request,
    response: end.response,
    timestamp: start.timestamp < end.timestamp ? start.timestamp : end.timestamp,
    latencyMs: end.latencyMs,
    status: end.status,
    error: end.error,
    metadata: start.metadata == null && end.metadata == null
        ? null
        : {...?start.metadata, ...?end.metadata},
  );
}
