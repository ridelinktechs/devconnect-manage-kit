import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/preferences/app_preferences.dart';
import '../../../models/device_info.dart';
import '../../../models/network/breakpoint.dart';
import '../../../server/providers/server_providers.dart';
import '../../../server/ws_message_handler.dart';
import '../../network_inspector/presentation/edit/header_rows.dart';

/// The breakpoint rules, saved in the preferences under `breakpointRules`.
final breakpointRulesProvider =
    NotifierProvider<BreakpointRulesNotifier, List<BreakpointRule>>(
      BreakpointRulesNotifier.new,
    );

class BreakpointRulesNotifier extends Notifier<List<BreakpointRule>> {
  static const _key = 'breakpointRules';
  var _sequence = 0;

  @override
  List<BreakpointRule> build() {
    listenSelf((previous, rules) {
      if (previous != null) {
        AppPreferences().set(_key, [for (final r in rules) r.toJson()]);
      }
    });
    return [
      for (final json in AppPreferences().get<List>(_key) ?? const [])
        ?BreakpointRule.tryParse(json),
    ];
  }

  /// A new rule with no pattern yet: it stops nothing until it has one.
  BreakpointRule add() {
    final rule = BreakpointRule(
      id: 'bp_${DateTime.now().millisecondsSinceEpoch}_${_sequence++}',
    );
    state = [...state, rule];
    return rule;
  }

  void update(BreakpointRule rule) =>
      state = [for (final r in state) r.id == rule.id ? rule : r];

  void remove(String id) => state = [
    for (final r in state)
      if (r.id != id) r,
  ];
}

/// Whether [device] takes breakpoints: its SDK has them and its session
/// is trusted (on this machine, or paired).
bool takesBreakpoints(DeviceInfo device) =>
    device.capabilities.contains('breakpoints') &&
    (device.trust == 'loopback' || device.trust == 'pairing');

/// The rules devices get: those with a usable pattern.
List<Map<String, dynamic>> breakpointWireRules(List<BreakpointRule> rules) => [
  for (final r in rules)
    if (r.patternError == null) r.toJson(),
];

/// How each device that takes breakpoints answered the rules last sent to
/// it, null while it hasn't. They go out on every change and when such a
/// device connects (the SDKs drop them with the session).
final breakpointSyncProvider =
    NotifierProvider<BreakpointSyncNotifier, Map<String, CommandResult?>>(
      BreakpointSyncNotifier.new,
    );

class BreakpointSyncNotifier extends Notifier<Map<String, CommandResult?>> {
  /// The last send to each device: only its answer counts.
  final _last = <String, Future<CommandResult>>{};

  @override
  Map<String, CommandResult?> build() {
    final handler = ref.watch(wsMessageHandlerProvider);
    final subs = <StreamSubscription<Object?>>[
      handler.onDeviceConnected.listen((device) {
        if (takesBreakpoints(device)) _send(device.deviceId);
      }),
      handler.onDeviceDisconnected.listen((deviceId) {
        _last.remove(deviceId);
        if (state.containsKey(deviceId)) state = {...state}..remove(deviceId);
      }),
    ];
    ref.onDispose(() {
      for (final s in subs) {
        s.cancel();
      }
    });
    ref.listen(breakpointRulesProvider, (_, _) {
      for (final device in ref.read(connectedDevicesProvider)) {
        if (takesBreakpoints(device)) _send(device.deviceId);
      }
    });
    return const {};
  }

  void _send(String deviceId) {
    final sent = ref
        .read(wsMessageHandlerProvider)
        .updateBreakpoints(
          deviceId,
          breakpointWireRules(ref.read(breakpointRulesProvider)),
        );
    _last[deviceId] = sent;
    state = {...state, deviceId: null};
    sent.then((result) {
      if (ref.mounted &&
          identical(_last[deviceId], sent) &&
          state.containsKey(deviceId)) {
        state = {...state, deviceId: result};
      }
    });
  }
}

/// Requests devices hold at a breakpoint, oldest first. A hit goes when
/// it is resumed, when its device's timeout passes, or when the device
/// disconnects.
final breakpointHitsProvider =
    NotifierProvider<BreakpointHitsNotifier, List<BreakpointHit>>(
      BreakpointHitsNotifier.new,
    );

class BreakpointHitsNotifier extends Notifier<List<BreakpointHit>> {
  @override
  List<BreakpointHit> build() {
    final handler = ref.watch(wsMessageHandlerProvider);
    final subs = <StreamSubscription<Object?>>[
      handler.onBreakpointHit.listen((payload) {
        final hit = BreakpointHit.fromPayload(
          payload,
          now: DateTime.now().millisecondsSinceEpoch,
        );
        if (hit == null) return;
        state = [
          for (final h in state)
            if (!_same(h, hit.deviceId, hit.hitId)) h,
          hit,
        ];
      }),
      handler.onBreakpointTimeout.listen(
        (p) => _drop((h) => _same(h, p['deviceId'], p['hitId'])),
      ),
      handler.onDeviceDisconnected.listen(
        (deviceId) => _drop((h) => h.deviceId == deviceId),
      ),
    ];
    ref.onDispose(() {
      for (final s in subs) {
        s.cancel();
      }
    });
    return const [];
  }

  static bool _same(BreakpointHit h, Object? deviceId, Object? hitId) =>
      h.deviceId == deviceId && h.hitId == hitId;

  void _drop(bool Function(BreakpointHit) gone) {
    if (state.any(gone)) {
      state = [
        for (final h in state)
          if (!gone(h)) h,
      ];
    }
  }

  /// Lets [hit]'s request go on: `continue`, with any [request] or
  /// [response] edits, or `abort`.
  Future<CommandResult> resume(
    BreakpointHit hit, {
    required String action,
    Map<String, dynamic>? request,
    Map<String, dynamic>? response,
  }) {
    _drop((h) => _same(h, hit.deviceId, hit.hitId));
    return ref
        .read(wsMessageHandlerProvider)
        .resumeBreakpoint(
          hit.deviceId,
          hit.hitId,
          action: action,
          request: request,
          response: response,
        );
  }
}

final selectedBreakpointHitIdProvider =
    NotifierProvider<_SelectedHitIdNotifier, String?>(
      _SelectedHitIdNotifier.new,
    );

class _SelectedHitIdNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void set(String? id) => state = id;
}

/// What "Continue with edits" sends for a hit's [original] request or
/// response: only the fields that changed, so a body shown cut or as a
/// placeholder goes on as the app had it unless it was edited.
Map<String, dynamic> breakpointEdits(
  Map<String, dynamic> original, {
  String? method,
  String? url,
  int? status,
  required Map<String, String> headers,
  required String body,
}) {
  final before = original['headers'];
  return {
    if (method != null &&
        method != '${original['method'] ?? 'GET'}'.toUpperCase())
      'method': method,
    if (url != null && url != '${original['url'] ?? ''}') 'url': url,
    if (status != null && status != original['status']) 'status': status,
    if (!mapEquals(headers, {
      if (before is Map)
        for (final MapEntry(:key, :value) in before.entries) '$key': '$value',
    }))
      'headers': headers,
    if (body != editableBody(original['body'])) 'body': body,
  };
}
