import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../components/inputs/search_field.dart';
import '../../../../core/providers/retention_provider.dart';
import '../../../../core/theme/chrome_palette.dart';
import '../../../../core/theme/color_tokens.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../../models/device_info.dart';
import '../../../../core/theme/theme_provider.dart';
import '../../../settings/presentation/sections/server_section.dart';
import '../../provider/all_events_provider.dart';
import '../buttons/icon_btn.dart';
import '../status/reload_pill.dart';
import '../status/server_status_pill.dart';

/// Top toolbar of the All Events page.
///
/// Three regions, left → right:
///   1. **Identity** — title, live event count, server status pill,
///      reload-connection pill.
///   2. **Search** — search field that drives [allEventsSearchProvider].
///   3. **Actions** — auto-scroll, sort order, and clear-all grouped in a
///      single rounded container.
class Header extends ConsumerWidget {
  final ValueNotifier<int> eventCount;
  /// Count BEFORE the display-limit trim. When this is greater than
  /// [eventCount], the header renders a "Showing N of M" hint so users
  /// know entries are being hidden (not deleted) by the All Events
  /// display cap.
  final ValueNotifier<int> untrimmedCount;
  final bool serverRunning;
  final int port;
  final int deviceCount;
  final List<DeviceInfo> devices;
  final bool autoScroll;
  final bool restarting;
  final bool reloading;
  final bool hotRestarting;
  final VoidCallback onToggleAutoScroll;
  final VoidCallback onClear;
  final VoidCallback onReload;
  final VoidCallback onReloadApp;
  final VoidCallback onHotRestart;

  /// The search box's text, owned by the page so it can clear it.
  final TextEditingController? searchController;

  const Header({
    super.key,
    this.searchController,
    required this.eventCount,
    required this.untrimmedCount,
    required this.serverRunning,
    required this.port,
    required this.deviceCount,
    required this.devices,
    required this.autoScroll,
    required this.onToggleAutoScroll,
    required this.onClear,
    required this.restarting,
    required this.onReload,
    required this.reloading,
    required this.hotRestarting,
    required this.onReloadApp,
    required this.onHotRestart,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    // Port-occupied detection: server failed to start (typically "Address
    // already in use") AND is currently not running.
    final startError = ref.watch(serverStartErrorProvider);
    final portOccupied = !serverRunning && startError != null;
    // When a retention cap is set, show "current / cap" so the user can
    // Show "current / cap" whenever the aggregated All Events list is
    // capped (display-only filter or retention, whichever is active).
    // Counts against [allEventsDisplayLimitProvider] first because the
    // page header counts what's actually drawn.
    final displayPreset = ref.watch(allEventsDisplayLimitProvider);
    final displayLimit = displayPreset.limit;
    final displayLabel = displayPreset.label;

    return Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: isDark ? ColorTokens.darkBackground : Colors.white,
      ),
      child: Row(
        children: [
          // ── Left: Title + meta ──
          Icon(LucideIcons.activity, size: 16, color: ColorTokens.primary),
          const SizedBox(width: 8),
          Text(S.of(context).allEventsTitle, style: theme.textTheme.titleMedium),
          const SizedBox(width: 8),
          ValueListenableBuilder<int>(
            valueListenable: eventCount,
            builder: (_, count, __) => ValueListenableBuilder<int>(
              valueListenable: untrimmedCount,
              builder: (_, untrimmed, __) {
                final isTrimmed = displayLimit != null && untrimmed > count;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding:
                          const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: isDark
                            ? Colors.white.withValues(alpha: 0.08)
                            : Colors.black.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        displayLimit == null
                            ? '$count'
                            : '$count / $displayLabel',
                        style: chromeMono(
                          context,
                          size: 11,
                          color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
                          weight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (isTrimmed) ...[
                      const SizedBox(height: 2),
                      Text(
                        // Sort order is oldestFirst (set in
                        // all_events_provider.dart), so `untrimmed -
                        // count` is exactly the number of oldest
                        // entries being hidden by the cap.
                        S.of(context).eventsShowingCount(count, untrimmed),
                        style: chromeMono(
                          context,
                          size: 9,
                          color: isDark ? Colors.grey.shade600 : ColorTokens.mutedTextLight,
                          weight: FontWeight.w400,
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
          const SizedBox(width: 14),
          // Unified server-status pill — port + device count + state
          ServerStatusPill(
            serverRunning: serverRunning,
            portOccupied: portOccupied,
            port: port,
            deviceCount: deviceCount,
            startError: startError == null
                ? null
                : describeStartError(
                    S.of(context),
                    startError.error,
                    startError.port,
                  ),
          ),

          // Reload connection — sits next to the status pill so it's
          // obvious that this action restarts the server (and therefore
          // forces every connected SDK into its reconnect path).
          const SizedBox(width: 8),
          ReloadPill(
            restarting: restarting,
            tooltip: S.of(context).restartServer,
            onTap: restarting ? () {} : onReload,
          ),

          const SizedBox(width: 12),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 200),
                child: SearchField(
                  controller: searchController,
                  hintText: S.of(context).searchEvents,
                  onChanged: (v) =>
                      ref.read(allEventsSearchProvider.notifier).set(v),
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),

          // ── Action group ──
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.04)
                  : Colors.black.withValues(alpha: 0.04),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Reload-app buttons were here — moved to a draggable
                // floating FAB (see `DraggableReloadFab` rendered in the
                // page-level Stack) so the button stays out of the user's
                // way during long debug sessions.
                IconBtn(
                  icon: LucideIcons.arrowDownToLine,
                  tooltip: S.of(context).autoScroll,
                  isActive: autoScroll,
                  onTap: onToggleAutoScroll,
                ),
                const SizedBox(width: 2),
                Consumer(
                  builder: (context, ref, _) {
                    final sort = ref.watch(allEventsSortOrderProvider);
                    final isNewest = sort == SortOrder.newestFirst;
                    return IconBtn(
                      icon: isNewest ? LucideIcons.arrowUpNarrowWide : LucideIcons.arrowDownNarrowWide,
                      tooltip: isNewest ? S.of(context).newestFirst : S.of(context).oldestFirst,
                      isActive: isNewest,
                      onTap: () => ref.read(allEventsSortOrderProvider.notifier).set(
                          isNewest ? SortOrder.oldestFirst : SortOrder.newestFirst),
                    );
                  },
                ),
                const SizedBox(width: 2),
                Container(
                  width: 1,
                  height: 18,
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.08)
                      : Colors.black.withValues(alpha: 0.08),
                ),
                const SizedBox(width: 2),
                IconBtn(
                  icon: LucideIcons.trash2,
                  tooltip: S.of(context).clearAll,
                  isDanger: true,
                  onTap: onClear,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}