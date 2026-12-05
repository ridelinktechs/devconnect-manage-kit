import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/app_version_provider.dart';
import '../../core/providers/pairing_code_provider.dart';
import '../../features/device_history/provider/device_history_providers.dart';
import '../../models/device_info.dart';
import '../ws_message_handler.dart';
import '../ws_server.dart';

final wsServerProvider = Provider<WsServer>((ref) {
  final server = WsServer();
  ref.listen(
    appVersionProvider,
    (_, v) => server.version = v.value ?? '',
    fireImmediately: true,
  );
  ref.listen(
    pairingCodeProvider,
    (_, code) => server.pairingCode = code,
    fireImmediately: true,
  );
  ref.onDispose(() { server.dispose(); });
  return server;
});

final wsMessageHandlerProvider = Provider<WsMessageHandler>((ref) {
  final server = ref.watch(wsServerProvider);
  final handler = WsMessageHandler(server: server);
  ref.onDispose(() => handler.dispose());
  return handler;
});

final connectedDevicesProvider =
    NotifierProvider<ConnectedDevicesNotifier, List<DeviceInfo>>(
        ConnectedDevicesNotifier.new);

/// Mirrors connect/disconnect events into the persistent device history.
/// Kept separate from [connectedDevicesProvider] so the in-memory list and
/// the persisted log can evolve independently.
final deviceHistoryMirrorProvider = Provider<void>((ref) {
  final handler = ref.watch(wsMessageHandlerProvider);
  // Use watch (not read) so the mirror re-subscribes if the history
  // notifier is ever recreated (e.g., in tests with provider overrides).
  final history = ref.watch(deviceHistoryProvider.notifier);

  final connectSub = handler.onDeviceConnected.listen(history.onConnected);
  final disconnectSub =
      handler.onDeviceDisconnected.listen(history.onDisconnected);

  ref.onDispose(() {
    connectSub.cancel();
    disconnectSub.cancel();
  });
});

/// null = no selection (show nothing), 'all' = show all, deviceId = filter
const allDevicesValue = '__all__';

final selectedDeviceProvider =
    NotifierProvider<SelectedDeviceNotifier, String?>(
        SelectedDeviceNotifier.new);

/// Devices the user hid from "All devices": still connected, counted and
/// listed in the bottom bar, but while every device is picked their events
/// stay out of the pages.
final hiddenDevicesProvider =
    NotifierProvider<HiddenDevicesNotifier, Set<String>>(
      HiddenDevicesNotifier.new,
    );

class HiddenDevicesNotifier extends Notifier<Set<String>> {
  @override
  Set<String> build() => const {};

  /// Hides [deviceId] from "All devices", or shows it there again.
  void toggle(String deviceId) => state = state.contains(deviceId)
      ? ({...state}..remove(deviceId))
      : {...state, deviceId};
}

/// Whether the pages show events from a device: only the picked one, or
/// with "All devices" every one that isn't hidden; none while nothing is
/// picked.
final shownDeviceProvider = Provider<bool Function(String deviceId)>((ref) {
  final selected = ref.watch(selectedDeviceProvider);
  final hidden = ref.watch(hiddenDevicesProvider);
  return (deviceId) => selected == allDevicesValue
      ? !hidden.contains(deviceId)
      : deviceId == selected;
});

/// Whether rows name the app and device an event came from: only while
/// every device is picked, as one picked device needs no naming.
final namesSourceProvider = Provider<bool>(
  (ref) => ref.watch(selectedDeviceProvider) == allDevicesValue,
);

/// Keeps the selection on a connected device; see [followSelection].
final autoSelectDeviceProvider = Provider<void>((ref) {
  ref.watch(connectedDevicesProvider);
  ref.watch(selectedDeviceProvider);
  Future.microtask(ref.read(selectedDeviceProvider.notifier).follow);
});

/// What to select among [devices]: the user's [picked] device (or all of
/// them) while it's connected, else [selected] while it is, else the first.
String? followSelection(
  List<DeviceInfo> devices, {
  required String? selected,
  required String? picked,
}) {
  bool connected(String? id) =>
      id == allDevicesValue || devices.any((d) => d.deviceId == id);
  if (connected(picked)) return picked;
  if (connected(selected)) return selected;
  return devices.firstOrNull?.deviceId;
}

class ConnectedDevicesNotifier extends Notifier<List<DeviceInfo>> {
  @override
  List<DeviceInfo> build() {
    final handler = ref.watch(wsMessageHandlerProvider);
    final connectSub = handler.onDeviceConnected.listen((device) {
      final filtered = state.where((d) => d.deviceId != device.deviceId).toList();
      state = [...filtered, device];
    });
    final disconnectSub = handler.onDeviceDisconnected.listen((deviceId) {
      state = state.where((d) => d.deviceId != deviceId).toList();
    });
    ref.onDispose(() {
      connectSub.cancel();
      disconnectSub.cancel();
    });
    return [];
  }
}

class SelectedDeviceNotifier extends Notifier<String?> {
  /// The user's last pick, selected again whenever it's connected.
  String? _picked;

  @override
  String? build() => null;

  /// The user picks a device id or [allDevicesValue].
  void select(String deviceId) {
    _picked = deviceId;
    state = deviceId;
  }

  /// Moves the selection as [followSelection] says.
  void follow() {
    if (!ref.mounted) return;
    final next = followSelection(
      ref.read(connectedDevicesProvider),
      selected: state,
      picked: _picked,
    );
    if (next != state) state = next;
  }
}
