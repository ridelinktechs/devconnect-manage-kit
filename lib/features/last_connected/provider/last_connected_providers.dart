import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/preferences/app_preferences.dart';
import '../../../models/device_info.dart';
import '../../../models/disconnected_session.dart';
import '../../../models/log/log_entry.dart';
import '../../../server/providers/server_providers.dart';
import '../../benchmark/provider/benchmark_providers.dart';
import '../../console/provider/console_providers.dart';
import '../../display/provider/display_providers.dart';
import '../../error_inspector/provider/error_providers.dart';
import '../../network_inspector/provider/network_providers.dart';
import '../../performance/provider/performance_providers.dart';
import '../../round/provider/round_providers.dart';
import '../../state_inspector/provider/state_providers.dart';
import '../../storage_viewer/provider/storage_providers.dart';
import 'history_store.dart';

/// A device back within this long after leaving reloaded; one that stays
/// away longer has its session saved to History.
const _disconnectTimeout = Duration(seconds: 15);

/// History keeps at most this many sessions and bytes on disk, dropping
/// the oldest first.
const historyMaxSessions = 50;
const historyMaxBytes = 200 * 1024 * 1024;

/// What an app's live data shows where it reloaded, when it's kept.
const reloadMarkerMessage = '── App reloaded ──';

/// "Clear data when an app reloads" (Settings → Display & data). Off: the
/// app's data stays, with a [reloadMarkerMessage] log where it reloaded.
/// On: the data moves to History first.
final clearOnReloadProvider = NotifierProvider<ClearOnReloadNotifier, bool>(
  ClearOnReloadNotifier.new,
);

class ClearOnReloadNotifier extends Notifier<bool> {
  static const _key = 'clearOnReload';

  @override
  bool build() => AppPreferences().get<bool>(_key) ?? false;

  void set(bool value) {
    state = value;
    AppPreferences().set(_key, value);
  }
}

final lastConnectedProvider =
    NotifierProvider<LastConnectedNotifier, List<DisconnectedSession>>(
        LastConnectedNotifier.new);

/// History, oldest first: sessions of devices that left or reloaded, and
/// imported ones. Saved by [historyStoreProvider]; only the user removes
/// them. Also applies [clearOnReloadProvider] when an app comes back.
class LastConnectedNotifier extends Notifier<List<DisconnectedSession>> {
  final Map<String, Timer> _pendingTimers = {};
  final Map<String, DeviceInfo> _pendingDevices = {};

  /// Devices seen connecting: by the time a disconnect gets here, the
  /// connected list may already have dropped the device.
  final Map<String, DeviceInfo> _seen = {};

  /// Sizes of the saved files, by session id.
  final _sizes = <String, int>{};

  /// Ids of events History already has that the lists still show, by
  /// device, so its next session holds only newer ones.
  final _saved = <String, Set<Object?>>{};

  /// Counts [clearAll]s, so a load that started before one is dropped.
  int _clears = 0;

  late HistoryStore _store;

  @override
  List<DisconnectedSession> build() {
    for (final d in ref.read(connectedDevicesProvider)) {
      _seen[d.deviceId] = d;
    }
    _store = ref.watch(historyStoreProvider);
    final handler = ref.watch(wsMessageHandlerProvider);
    final connectSub = handler.onDeviceConnected.listen(_onDeviceConnected);
    final disconnectSub =
        handler.onDeviceDisconnected.listen(_onDeviceDisconnected);
    ref.onDispose(() {
      connectSub.cancel();
      disconnectSub.cancel();
      for (final timer in _pendingTimers.values) {
        timer.cancel();
      }
      _pendingTimers.clear();
    });
    _load();
    return [];
  }

  Future<void> _load() async {
    final clears = _clears;
    final List<(DisconnectedSession, int)> saved;
    try {
      saved = await _store.load();
    } catch (e) {
      developer.log('History could not load', name: 'DevConnect', error: e);
      return;
    }
    if (!ref.mounted || clears != _clears || saved.isEmpty) return;
    for (final (session, size) in saved) {
      _sizes[session.id] = size;
    }
    state = [for (final (session, _) in saved) session, ...state]
      ..sort((a, b) => a.savedAt.compareTo(b.savedAt));
    _cap();
  }

  void _onDeviceConnected(DeviceInfo device) {
    final id = device.deviceId;
    _pendingTimers.remove(id)?.cancel();
    // Still connected (its socket was replaced) or back within the timeout.
    final reloaded = _seen[id] ?? _pendingDevices.remove(id);
    _seen[id] = device;
    final current = snapshot(reloaded ?? device, origin: SessionOrigin.reload);
    if (current.totalEvents == 0) return;
    if (ref.read(clearOnReloadProvider)) {
      // One that stayed away comes back to data History already has.
      if (reloaded != null) _saveNew(reloaded, SessionOrigin.reload);
      _clearDevice(id);
    } else {
      final now = DateTime.now();
      ref.read(consoleEntriesProvider.notifier).addDesktopLog(LogEntry(
        id: 'reload-$id-${now.microsecondsSinceEpoch}',
        deviceId: id,
        level: LogLevel.info,
        message: reloadMarkerMessage,
        timestamp: now.millisecondsSinceEpoch,
        tag: 'devconnect',
      ));
    }
  }

  void _onDeviceDisconnected(String deviceId) {
    final device = _seen.remove(deviceId) ??
        ref
            .read(connectedDevicesProvider)
            .where((d) => d.deviceId == deviceId)
            .firstOrNull;
    if (device == null) return;
    final leftAt = DateTime.now();
    _pendingDevices[deviceId] = device;
    _pendingTimers[deviceId]?.cancel();
    _pendingTimers[deviceId] = Timer(_disconnectTimeout, () {
      _pendingTimers.remove(deviceId);
      _pendingDevices.remove(deviceId);
      _saveNew(device, SessionOrigin.disconnect, savedAt: leftAt);
    });
  }

  void _clearDevice(String deviceId) {
    _saved.remove(deviceId);
    ref.read(consoleEntriesProvider.notifier).clearDevice(deviceId);
    ref.read(networkEntriesProvider.notifier).clearDevice(deviceId);
    ref.read(stateChangesProvider.notifier).clearDevice(deviceId);
    ref.read(storageEntriesProvider.notifier).clearDevice(deviceId);
    ref.read(errorEntriesProvider.notifier).clearDevice(deviceId);
    ref.read(displayEntriesProvider.notifier).clearDevice(deviceId);
    ref.read(asyncOperationEntriesProvider.notifier).clearDevice(deviceId);
    ref.read(benchmarkEntriesProvider.notifier).clearDevice(deviceId);
    ref.read(performanceEntriesProvider.notifier).clearDevice(deviceId);
    ref.read(memoryLeakEntriesProvider.notifier).clearDevice(deviceId);
    ref.read(graphqlEntriesProvider.notifier).clearDevice(deviceId);
    ref.read(websocketEntriesProvider.notifier).clearDevice(deviceId);
    ref.read(grpcEntriesProvider.notifier).clearDevice(deviceId);
    ref.read(mockAuditEntriesProvider.notifier).clearDevice(deviceId);
  }

  /// [device]'s events in every list but those whose id is in [skip], as a
  /// session saved at [savedAt] (now by default).
  DisconnectedSession snapshot(
    DeviceInfo device, {
    SessionOrigin origin = SessionOrigin.disconnect,
    DateTime? savedAt,
    Set<Object?> skip = const {},
  }) {
    // Every entry type has a deviceId, but they share no type.
    List<T> of<T>(List<T> all) => [
      for (final e in all)
        if ((e as dynamic).deviceId == device.deviceId &&
            !skip.contains((e as dynamic).id))
          e,
    ];
    return DisconnectedSession(
      origin: origin,
      deviceInfo: device,
      savedAt: savedAt ?? DateTime.now(),
      logs: of(ref.read(consoleEntriesProvider)),
      networkEntries: of(ref.read(networkEntriesProvider)),
      stateChanges: of(ref.read(stateChangesProvider)),
      storageEntries: of(ref.read(storageEntriesProvider)),
      errors: of(ref.read(errorEntriesProvider)),
      display: of(ref.read(displayEntriesProvider)),
      asyncOps: of(ref.read(asyncOperationEntriesProvider)),
      benchmarks: of(ref.read(benchmarkEntriesProvider)),
      performance: of(ref.read(performanceEntriesProvider)),
      leaks: of(ref.read(memoryLeakEntriesProvider)),
      graphql: of(ref.read(graphqlEntriesProvider)),
      websocket: of(ref.read(websocketEntriesProvider)),
      grpc: of(ref.read(grpcEntriesProvider)),
      mockAudit: of(ref.read(mockAuditEntriesProvider)),
    );
  }

  /// Saves [device]'s events History doesn't have yet as a session.
  void _saveNew(
    DeviceInfo device,
    SessionOrigin origin, {
    DateTime? savedAt,
  }) {
    final id = device.deviceId;
    final saved = _saved[id] ?? const <Object?>{};
    final session =
        snapshot(device, origin: origin, savedAt: savedAt, skip: saved);
    if (session.totalEvents == 0) return;
    add(session);
    _saved[id] = {
      ...saved,
      for (final e in session.events) (e as dynamic).id,
    };
  }

  /// Adds [session] to History and saves it.
  void add(DisconnectedSession session) {
    state = [...state, session];
    _cap();
    _save(session);
  }

  Future<void> _save(DisconnectedSession session) async {
    try {
      final size = await _store.save(session);
      if (size == null || !ref.mounted) return;
      if (state.any((s) => s.id == session.id)) {
        _sizes[session.id] = size;
        _cap();
      } else {
        // Removed while it was being written.
        await _store.delete(session.id);
      }
    } catch (e) {
      developer.log(
        'History could not save session ${session.id}',
        name: 'DevConnect',
        error: e,
      );
    }
  }

  /// Drops the oldest sessions past [historyMaxSessions] or
  /// [historyMaxBytes].
  void _cap() {
    var bytes = state.fold(0, (sum, s) => sum + (_sizes[s.id] ?? 0));
    var count = state.length;
    final drop = <String>{};
    for (final s in state) {
      if (count <= historyMaxSessions && bytes <= historyMaxBytes) break;
      drop.add(s.id);
      count--;
      bytes -= _sizes[s.id] ?? 0;
    }
    if (drop.isNotEmpty) _removeAll(drop);
  }

  void _removeAll(Set<String> ids) {
    state = state.where((s) => !ids.contains(s.id)).toList();
    for (final id in ids) {
      _sizes.remove(id);
      _store.delete(id);
    }
  }

  void clearAll() {
    _clears++;
    _removeAll({for (final s in state) s.id});
  }

  void removeSession(String id) => _removeAll({id});
}
