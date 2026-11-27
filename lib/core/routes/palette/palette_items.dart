import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../components/layout/sidebar.dart';
import '../../../features/benchmark/provider/benchmark_providers.dart';
import '../../../features/console/provider/console_providers.dart';
import '../../../features/custom_commands/provider/custom_commands_providers.dart';
import '../../../features/display/provider/display_providers.dart';
import '../../../features/error_inspector/provider/error_providers.dart';
import '../../../features/layout_inspector/provider/layout_providers.dart';
import '../../../features/network_inspector/provider/network_providers.dart';
import '../../../features/performance/provider/performance_providers.dart';
import '../../../features/state_inspector/provider/state_providers.dart';
import '../../../features/storage_viewer/provider/storage_providers.dart';
import '../../../server/providers/server_providers.dart';
import '../../providers/tab_visibility_provider.dart';
import '../../theme/theme_provider.dart';
import '../../utils/app/reload_apps.dart';
import '../../utils/format/log_message_summary.dart';
import '../page_hooks.dart';
import '../reveal.dart';

/// One thing the command palette can do: open a page, run an action or
/// show a recent event. [kind] groups it ("Page", "Action", "Log", ...).
class PaletteItem {
  final IconData icon;
  final String title;
  final String kind;
  final String? detail;
  final void Function(BuildContext context) run;

  const PaletteItem({
    required this.icon,
    required this.title,
    required this.kind,
    this.detail,
    required this.run,
  });
}

/// How many of each kind of recent event the palette searches.
const _recent = 200;

final _time = DateFormat('HH:mm:ss');

String _at(int ms) => _time.format(DateTime.fromMillisecondsSinceEpoch(ms));

/// The palette's pages and actions, then recent logs, requests, errors
/// and state changes, newest first. [path] is the page shown now.
List<PaletteItem> paletteItems(WidgetRef ref, String path) {
  final shown = shownSidebarIndexes(ref.read(tabVisibilityProvider));
  final clear = _clearFor(path, ref);
  final devices = ref.read(connectedDevicesProvider);
  final selected = ref.read(selectedDeviceProvider);
  final target =
      devices.where((d) => d.deviceId == selected).firstOrNull ??
      (devices.length == 1 ? devices.single : null);
  final isDark = ref.read(themeModeProvider) == ThemeMode.dark;
  void go(BuildContext context, String to) => GoRouter.of(context).go(to);
  PaletteItem entry(
    IconData icon,
    String title,
    String kind,
    String detail,
    String page,
    String id,
    String deviceId,
  ) => PaletteItem(
    icon: icon,
    title: title,
    kind: kind,
    detail: detail,
    run: (context) =>
        revealEntry(context, ref, path: page, id: id, deviceId: deviceId),
  );

  return [
    for (final (n, i) in shown.indexed)
      PaletteItem(
        icon: sidebarItems[i].icon,
        title: sidebarItems[i].label,
        kind: 'Page',
        detail: n < 9 ? commandLabel('${n + 1}') : null,
        run: (context) => go(context, sidebarItems[i].routePath),
      ),
    if (clear != null)
      PaletteItem(
        icon: LucideIcons.trash2,
        title: 'Clear this page',
        kind: 'Action',
        run: (_) => clear(),
      ),
    PaletteItem(
      icon: isDark ? LucideIcons.sun : LucideIcons.moon,
      title: isDark ? 'Switch to the light theme' : 'Switch to the dark theme',
      kind: 'Action',
      run: (_) => ref.read(themeModeProvider.notifier).toggle(),
    ),
    PaletteItem(
      icon: LucideIcons.settings,
      title: 'Open settings',
      kind: 'Action',
      run: (context) => go(context, '/settings'),
    ),
    PaletteItem(
      icon: LucideIcons.panelLeft,
      title: 'Fold or unfold the sidebar',
      kind: 'Action',
      run: (_) => ref.read(sidebarCollapsedProvider.notifier).toggle(),
    ),
    if (target != null) ...[
      PaletteItem(
        icon: LucideIcons.scanSearch,
        title: 'Capture layout',
        kind: 'Action',
        detail: target.deviceName,
        run: (context) {
          ref.read(layoutSnapshotsProvider.notifier).capture(target.deviceId);
          go(context, '/layout');
        },
      ),
      PaletteItem(
        icon: LucideIcons.refreshCw,
        title: 'Reload the app',
        kind: 'Action',
        detail: reloadShortcutLabel(hotRestart: false),
        run: (context) => reloadApps(context, ref),
      ),
    ],
    for (final log in ref.read(consoleEntriesProvider).reversed.take(_recent))
      entry(
        LucideIcons.terminal,
        summarizeLogMessage(log.message),
        'Log',
        '${log.level.name} · ${_at(log.timestamp)}',
        '/console',
        log.id,
        log.deviceId,
      ),
    for (final req in ref.read(networkEntriesProvider).reversed.take(_recent))
      entry(
        LucideIcons.globe,
        '${req.method} ${req.url}',
        'Network',
        '${req.statusCode > 0 ? req.statusCode : (req.error != null ? 'failed' : 'pending')} · ${_at(req.startTime)}',
        '/network',
        req.id,
        req.deviceId,
      ),
    for (final err in ref.read(errorEntriesProvider).reversed.take(_recent))
      entry(
        LucideIcons.triangleAlert,
        err.message,
        'Error',
        '${err.severity.name} · ${_at(err.timestamp)}',
        '/errors',
        err.id,
        err.deviceId,
      ),
    for (final change in ref.read(stateChangesProvider).reversed.take(_recent))
      entry(
        LucideIcons.layers,
        change.actionName,
        'State',
        '${change.stateManagerType} · ${_at(change.timestamp)}',
        '/state',
        change.id,
        change.deviceId,
      ),
  ];
}

/// What "Clear this page" empties on the page at [path], if anything.
VoidCallback? _clearFor(String path, WidgetRef ref) => switch (path) {
  '/all' => () {
    for (final clear in [
      ref.read(consoleEntriesProvider.notifier).clear,
      ref.read(networkEntriesProvider.notifier).clear,
      ref.read(stateChangesProvider.notifier).clear,
      ref.read(storageEntriesProvider.notifier).clear,
      ref.read(displayEntriesProvider.notifier).clear,
      ref.read(asyncOperationEntriesProvider.notifier).clear,
      ref.read(errorEntriesProvider.notifier).clear,
      ref.read(performanceEntriesProvider.notifier).clear,
      ref.read(memoryLeakEntriesProvider.notifier).clear,
      ref.read(benchmarkEntriesProvider.notifier).clear,
    ]) {
      clear();
    }
  },
  '/console' => ref.read(consoleEntriesProvider.notifier).clear,
  '/network' => ref.read(networkEntriesProvider.notifier).clear,
  '/state' => ref.read(stateChangesProvider.notifier).clear,
  '/storage' => ref.read(storageEntriesProvider.notifier).clear,
  '/performance' => ref.read(performanceEntriesProvider.notifier).clear,
  '/memory-leaks' => ref.read(memoryLeakEntriesProvider.notifier).clear,
  '/benchmark' => ref.read(benchmarkEntriesProvider.notifier).clear,
  '/errors' => ref.read(errorEntriesProvider.notifier).clear,
  '/display' => ref.read(displayEntriesProvider.notifier).clear,
  '/async' => ref.read(asyncOperationEntriesProvider.notifier).clear,
  '/commands' => ref.read(commandRunsProvider.notifier).clear,
  _ => null,
};
