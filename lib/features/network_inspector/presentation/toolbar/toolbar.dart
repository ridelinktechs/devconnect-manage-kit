import '../../../settings/presentation/tips/page_guide_button.dart';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../components/inputs/search_field.dart';
import '../../../../components/misc/retention_hint.dart';
import '../../../../core/theme/color_tokens.dart';
import '../../../../core/providers/app_update_provider.dart';
import '../../../../core/theme/theme_provider.dart';
import '../../../../core/utils/files/save_file.dart';
import '../../../../core/utils/ui/toast_utils.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../../core/providers/retention_provider.dart';
import '../../../round/provider/round_providers.dart';
import '../../export/har.dart';
import '../../provider/network_control.dart';
import '../../provider/network_providers.dart';
import 'clear_stale_btn.dart';
import 'icon_btn.dart';
import 'segment_group.dart';

/// The Network page's tabs, in order.
enum NetworkTab { http, protocols, mockAudit, breakpoints }

/// Top toolbar of the Network Inspector page.
///
/// Four regions, left → right:
///   1. **Identity** — title, live event count
///   2. **Method filter** — GET / POST / PUT / PATCH / DELETE chips
///   3. **Source filter** — App / Library / System chips
///   4. **Search + Actions** — search field, auto-scroll, sort, clear-stale,
///      clear-all grouped in a rounded container.
///
/// Only the conditions menu, [search] and Clear act on the other [tab]s:
/// the search box filters, and Clear empties, the active tab's lists.
class Toolbar extends ConsumerWidget {
  final ValueNotifier<int> count;
  final bool autoScroll;
  final VoidCallback onToggleAutoScroll;
  final NetworkTab tab;
  final TextEditingController search;

  const Toolbar({
    super.key,
    required this.count,
    required this.autoScroll,
    required this.onToggleAutoScroll,
    required this.tab,
    required this.search,
  });

  void _clear(WidgetRef ref) {
    switch (tab) {
      case NetworkTab.http:
        ref.read(networkEntriesProvider.notifier).clear();
      case NetworkTab.protocols:
        ref.read(graphqlEntriesProvider.notifier).clear();
        ref.read(websocketEntriesProvider.notifier).clear();
        ref.read(grpcEntriesProvider.notifier).clear();
      case NetworkTab.mockAudit:
        ref.read(mockAuditEntriesProvider.notifier).clear();
      case NetworkTab.breakpoints:
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final http = tab == NetworkTab.http;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final methodFilter = ref.watch(networkMethodFilterProvider);
    final sourceFilter = ref.watch(networkSourceFilterProvider);
    final statusFilter = ref.watch(networkStatusFilterProvider);
    final searchBodies = ref.watch(networkSearchBodiesProvider);
    final networkPreset = ref.watch(networkPresetProvider);
    final retentionPreset = ref.watch(retentionLimitProvider);
    final retentionLimit = retentionPreset.limit;
    final retentionLabel = retentionPreset.label;
    final capped = ref.watch(networkDisplayProvider);

    return Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: isDark ? ColorTokens.darkBackground : Colors.white,
        border: Border(
          bottom: BorderSide(
            color: isDark
                ? Colors.white.withValues(alpha: 0.06)
                : Colors.black.withValues(alpha: 0.06),
          ),
        ),
      ),
      child: Row(
        children: [
          // Title + count
          Icon(LucideIcons.globe, size: 16, color: ColorTokens.primary),
          const SizedBox(width: 8),
          Text(S.of(context).networkTitle, style: theme.textTheme.titleMedium),
          const PageGuideButton(route: '/network'),
          const SizedBox(width: 8),
          if (http)
            ValueListenableBuilder<int>(
              valueListenable: count,
              builder: (_, c, _) {
                return RetentionHint(
                  count: c,
                  total: capped.total,
                  limit: retentionLimit,
                  limitLabel: retentionLabel,
                );
              },
            ),
          const SizedBox(width: 16),

          // Filters scroll sideways rather than overflow a narrow window.
          Expanded(
            child: !http ? const SizedBox.shrink() : Align(
              alignment: Alignment.centerLeft,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    // ── Method segment group ──
                    SegmentGroup(
                      isDark: isDark,
                      children: ['GET', 'POST', 'PUT', 'PATCH', 'DELETE'].map((m) {
                        final isActive = methodFilter == m;
                        final color = ColorTokens.httpMethodColor(m);
                        return SegmentChip(
                          label: m,
                          isActive: isActive,
                          color: color,
                          isMono: true,
                          onTap: () => ref
                              .read(networkMethodFilterProvider.notifier)
                              .set(isActive ? null : m),
                        );
                      }).toList(),
                    ),
                    const SizedBox(width: 10),

                    // ── Source segment group ──
                    SegmentGroup(
                      isDark: isDark,
                      children: [
                        SegmentChip(
                          label: S.of(context).networkSourceApp,
                          isActive: sourceFilter.contains('app'),
                          color: ColorTokens.primary,
                          onTap: () => _toggleSource(ref, 'app'),
                        ),
                        SegmentChip(
                          label: S.of(context).networkSourceLibrary,
                          isActive: sourceFilter.contains('library'),
                          color: ColorTokens.warning,
                          onTap: () => _toggleSource(ref, 'library'),
                        ),
                        SegmentChip(
                          label: S.of(context).networkSourceSystem,
                          isActive: sourceFilter.contains('system'),
                          color: ColorTokens.mutedText(context),
                          onTap: () => _toggleSource(ref, 'system'),
                        ),
                      ],
                    ),
                    const SizedBox(width: 10),

                    // ── Status segment group ──
                    SegmentGroup(
                      isDark: isDark,
                      children: [
                        for (final (filter, label, color) in [
                          (NetworkStatusFilter.success, '2xx', ColorTokens.success),
                          (NetworkStatusFilter.redirect, '3xx', ColorTokens.info),
                          (
                            NetworkStatusFilter.error,
                            S.of(context).networkErrors,
                            ColorTokens.error,
                          ),
                        ])
                          SegmentChip(
                            label: label,
                            isActive: statusFilter == filter,
                            color: color,
                            isMono: filter != NetworkStatusFilter.error,
                            onTap: () => ref
                                .read(networkStatusFilterProvider.notifier)
                                .set(statusFilter == filter ? null : filter),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),

          // Simulated network conditions for the apps' own requests.
          MenuAnchor(
            menuChildren: [
              for (final preset in NetworkPreset.values)
                MenuItemButton(
                  leadingIcon: Icon(
                    preset == networkPreset ? LucideIcons.check : null,
                    size: 14,
                  ),
                  onPressed: () =>
                      ref.read(networkPresetProvider.notifier).set(preset),
                  child: Text(networkPresetLabel(S.of(context), preset)),
                ),
            ],
            builder: (context, controller, _) => IconBtn(
              icon: networkPreset == NetworkPreset.offline
                  ? LucideIcons.wifiOff
                  : LucideIcons.gauge,
              tooltip:
                  '${S.of(context).networkConditions}: ${networkPresetLabel(S.of(context), networkPreset)}',
              isActive: networkPreset != NetworkPreset.normal,
              onTap: () =>
                  controller.isOpen ? controller.close() : controller.open(),
            ),
          ),
          const SizedBox(width: 4),
          if (http) ...[
            IconBtn(
              icon: LucideIcons.fileSearch,
              tooltip: S.of(context).networkSearchBodies,
              isActive: searchBodies,
              onTap: () => ref.read(networkSearchBodiesProvider.notifier).toggle(),
            ),
            const SizedBox(width: 4),
          ],
          // Search
          if (tab != NetworkTab.breakpoints) ...[
          SizedBox(
            width: 200,
            child: SearchField(
              controller: search,
              hintText: switch (tab) {
                NetworkTab.http => S.of(context).filterUrls,
                NetworkTab.protocols => S.of(context).networkProtocolsSearchHint,
                NetworkTab.mockAudit ||
                NetworkTab.breakpoints => S.of(context).networkMockAuditSearchHint,
              },
              onChanged: (v) =>
                  ref.read(networkSearchProvider.notifier).set(v),
            ),
          ),
          const SizedBox(width: 12),
          ],

          // ── Action group ──
          if (tab != NetworkTab.breakpoints)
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
                if (http) ...[
                IconBtn(
                  icon: LucideIcons.arrowDownToLine,
                  tooltip: S.of(context).autoScroll,
                  isActive: autoScroll,
                  onTap: onToggleAutoScroll,
                ),
                const SizedBox(width: 2),
                Consumer(
                  builder: (context, ref, _) {
                    final dir = ref.watch(scrollDirectionProvider);
                    final isTop = dir == ScrollDirection.top;
                    return IconBtn(
                      icon: isTop
                          ? LucideIcons.arrowUpNarrowWide
                          : LucideIcons.arrowDownNarrowWide,
                      tooltip: isTop ? S.of(context).newestFirst : S.of(context).oldestFirst,
                      isActive: isTop,
                      onTap: () => ref
                          .read(scrollDirectionProvider.notifier)
                          .set(isTop
                              ? ScrollDirection.bottom
                              : ScrollDirection.top),
                    );
                  },
                ),
                const SizedBox(width: 2),
                IconBtn(
                  icon: LucideIcons.fileDown,
                  tooltip: S.of(context).networkExportHar,
                  onTap: () => _exportHar(context, ref),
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
                // ── Clear stale (only when there are pending > 10min) ──
                Consumer(
                  builder: (context, ref, _) {
                    final staleCount =
                        ref.watch(staleNetworkCountProvider);
                    if (staleCount == 0) return const SizedBox.shrink();
                    return Padding(
                      padding: const EdgeInsets.only(right: 2),
                      child: ClearStaleBtn(
                        count: staleCount,
                        onTap: () {
                          final removed = ref
                              .read(networkEntriesProvider.notifier)
                              .clearStale();
                          if (removed > 0 && context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                duration: const Duration(seconds: 2),
                                content: Text(
                                  S.of(context).networkClearedStale(removed),
                                ),
                              ),
                            );
                          }
                        },
                      ),
                    );
                  },
                ),
                ],
                IconBtn(
                  icon: LucideIcons.trash2,
                  tooltip: switch (tab) {
                    NetworkTab.http => S.of(context).clear,
                    NetworkTab.protocols => S.of(context).networkClearProtocols,
                    NetworkTab.mockAudit ||
                    NetworkTab.breakpoints => S.of(context).networkClearMockAudit,
                  },
                  isDanger: true,
                  onTap: () => _clear(ref),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Saves the requests the list shows (current filters) as a HAR file.
Future<void> _exportHar(BuildContext context, WidgetRef ref) async {
  final entries = ref.read(filteredNetworkEntriesProvider);
  if (entries.isEmpty) {
    showInfoToast(context, message: S.of(context).networkNothingToExport);
    return;
  }
  final String content;
  try {
    content = const JsonEncoder.withIndent('  ').convert(
      buildHar(
        entries,
        creatorVersion: ref.read(appUpdateProvider).currentVersion ?? '',
      ),
    );
  } catch (e) {
    showErrorToast(context, message: S.of(context).networkHarExportFailed, error: '$e');
    return;
  }
  await saveTextFile(
    context,
    suggestedName: exportFileName('network', 'har'),
    typeLabel: 'HTTP Archive',
    extension: 'har',
    content: content,
  );
}

void _toggleSource(WidgetRef ref, String key) {
  ref.read(networkSourceFilterProvider.notifier).toggle(key);
}