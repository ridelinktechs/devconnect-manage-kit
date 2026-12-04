import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/generated/app_localizations.dart';
import '../../../models/network/network_entry.dart';
import '../../../server/providers/server_providers.dart';
import '../../../components/feedback/command_feedback.dart';

/// Network conditions the desktop can impose on the apps' HTTP traffic.
enum NetworkPreset {
  normal(0),
  slow(500),
  slow3g(2000),
  verySlow(5000),
  stalled(30000),

  /// The delay in [networkCustomLatencyProvider].
  custom(0),
  offline(0, isOffline: true);

  final int latencyMs;
  final bool isOffline;
  const NetworkPreset(this.latencyMs, {this.isOffline = false});
}

/// [p]'s name with its delay, as `Slow (+500 ms)`; [customMs] is the
/// custom condition's.
String networkPresetLabel(S loc, NetworkPreset p, {int customMs = 0}) =>
    switch (p) {
      NetworkPreset.normal => loc.networkPresetNormal,
      NetworkPreset.slow => loc.networkPresetSlow,
      NetworkPreset.slow3g => loc.networkPresetSlow3g,
      NetworkPreset.verySlow => loc.networkPresetVerySlow,
      NetworkPreset.stalled => loc.networkPresetStalled,
      NetworkPreset.custom =>
        '${loc.networkPresetCustom} (+${formatLatency(customMs)})',
      NetworkPreset.offline => loc.networkPresetOffline,
    };

/// [ms] as `850 ms`, `1.5 s` or `30 s`.
String formatLatency(int ms) {
  if (ms < 1000) return '$ms ms';
  final s = ms / 1000;
  return '${s == s.roundToDouble() ? s.round() : double.parse(s.toStringAsFixed(2))} s';
}

/// The most the custom condition may delay a request: two minutes.
const maxCustomLatencyMs = 120000;

/// The delay the custom condition adds before each request, in ms.
final networkCustomLatencyProvider =
    NotifierProvider<NetworkCustomLatencyNotifier, int>(
      NetworkCustomLatencyNotifier.new,
    );

class NetworkCustomLatencyNotifier extends Notifier<int> {
  @override
  int build() => 1000;

  void set(int ms) => state = ms.clamp(0, maxCustomLatencyMs);
}

/// The conditions applied to every connected app. Re-sent to a device when
/// it (re)connects, since a reloaded app starts back at normal.
final networkPresetProvider =
    NotifierProvider<NetworkPresetNotifier, NetworkPreset>(
      NetworkPresetNotifier.new,
    );

class NetworkPresetNotifier extends Notifier<NetworkPreset> {
  @override
  NetworkPreset build() {
    final handler = ref.watch(wsMessageHandlerProvider);
    final sub = handler.onDeviceConnected.listen((device) {
      if (state != NetworkPreset.normal) _apply(device.deviceId, state);
    });
    ref.onDispose(sub.cancel);
    return NetworkPreset.normal;
  }

  void set(NetworkPreset preset) {
    state = preset;
    for (final d in ref.read(connectedDevicesProvider)) {
      _apply(d.deviceId, preset);
    }
  }

  /// Delays every request by [ms], as the custom condition.
  void setCustom(int ms) {
    ref.read(networkCustomLatencyProvider.notifier).set(ms);
    set(NetworkPreset.custom);
  }

  void _apply(String deviceId, NetworkPreset p) => ref
      .read(wsMessageHandlerProvider)
      .setNetworkConditions(
        deviceId,
        latencyMs: p == NetworkPreset.custom
            ? ref.read(networkCustomLatencyProvider)
            : p.latencyMs,
        offline: p.isOffline,
      );
}

/// What Edit & resend sends instead of the captured request.
typedef ReplayEdit = ({
  String method,
  String url,
  Map<String, String> headers,
  String body,
});

/// Has the app send [entry]'s request again, as captured or as [edit]ed;
/// it shows up as a new request. Toasts how the app answered.
Future<void> replayNetworkRequest(
  BuildContext context,
  WidgetRef ref,
  NetworkEntry entry, {
  ReplayEdit? edit,
}) async {
  final done = S.of(context).networkReplaySent;
  final handler = ref.read(wsMessageHandlerProvider);
  final result = edit == null
      ? await handler.replayRequest(entry)
      : await handler.replayRequest(
          entry,
          method: edit.method,
          url: edit.url,
          headers: edit.headers,
          body: edit.body,
        );
  if (!context.mounted) return;
  showCommandResult(
    context,
    result,
    done: done,
    subtitle: '${(edit?.method ?? entry.method).toUpperCase()} '
        '${edit?.url ?? entry.url}',
  );
}
