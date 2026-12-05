import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../components/inputs/search_field.dart';
import '../../../../components/misc/retention_hint.dart';
import '../../../../core/providers/retention_provider.dart';
import '../../../../core/theme/color_tokens.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../../models/device_info.dart';
import '../../../../core/theme/theme_provider.dart';
import '../../../settings/presentation/sections/server_section.dart';
import '../../../settings/presentation/tips/page_guide_button.dart';
import '../../provider/all_events_provider.dart';
import '../buttons/icon_btn.dart';
import '../status/server_status.dart';

/// Top toolbar of the All Events page.
///
/// Three regions, left → right:
///   1. **Identity** — title, page guide, live event count, and the
///      server's bar with its stop and restart buttons.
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
  final VoidCallback onToggleAutoScroll;
  final VoidCallback onClear;
  final VoidCallback onReload;

  /// Stops the server.
  final VoidCallback onStop;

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
    required this.onStop,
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
          const PageGuideButton(route: '/all'),
          const SizedBox(width: 8),
          ValueListenableBuilder<int>(
            valueListenable: eventCount,
            builder: (_, count, _) => ValueListenableBuilder<int>(
              valueListenable: untrimmedCount,
              builder: (_, untrimmed, _) => RetentionHint(
                count: count,
                total: untrimmed,
                limit: displayLimit,
                limitLabel: displayLabel,
              ),
            ),
          ),
          const SizedBox(width: 16),
          // The server's bar leaves out its details when the search would
          // otherwise be squeezed out.
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) => Row(
                children: [
                  ServerStatus(
                    running: serverRunning,
                    portOccupied: portOccupied,
                    restarting: restarting,
                    port: port,
                    deviceCount: deviceCount,
                    startError: startError == null
                        ? null
                        : describeStartError(
                            S.of(context),
                            startError.error,
                            startError.port,
                          ),
                    compact: box.maxWidth < 480,
                    onRestart: onReload,
                    onStop: onStop,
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
                ],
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