import '../../../settings/presentation/tips/page_guide_button.dart';

import 'package:flutter/material.dart';
import '../../../../l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/utils/format/duration_format.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../components/feedback/empty_state_with_pulse.dart';
import '../../../../components/feedback/no_device_hint.dart';
import '../../../../components/inputs/focusable_tap.dart';
import '../../../../components/inputs/search_field.dart';
import '../../../../components/lists/follow_latest.dart';
import '../../../../components/misc/jump_to_latest_fab.dart';
import '../../../../core/routes/listen_while_shown.dart';
import '../../../../core/routes/page_hooks.dart';
import '../../../../core/theme/color_tokens.dart';
import '../../../../core/theme/theme_provider.dart';
import '../../../../models/log/benchmark_entry.dart';
import '../../../../server/providers/server_providers.dart';
import '../../../console/presentation/empty/no_match_state.dart';
import '../../../console/presentation/header/list_actions.dart';
import '../../provider/benchmark_providers.dart';
import '../detail/benchmark_detail.dart';
import '../detail/benchmark_duration_color.dart';

class BenchmarkPage extends ConsumerStatefulWidget {
  const BenchmarkPage({super.key});

  @override
  ConsumerState<BenchmarkPage> createState() => _BenchmarkPageState();
}

class _BenchmarkPageState extends ConsumerState<BenchmarkPage>
    with ListenWhileShown, FollowLatest {
  static const _path = '/benchmark';
  String? _selectedId;
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    listenWhileShown(filteredBenchmarkEntriesProvider, (_, _) => showNewest());
    PageHooks.closeDetail[_path] = () {
      if (_selectedId == null) return false;
      setState(() => _selectedId = null);
      return true;
    };
  }

  @override
  void dispose() {
    PageHooks.closeDetail.remove(_path);
    _search.dispose();
    super.dispose();
  }

  /// No rows: the search hides them, no device is picked, or none came.
  Widget _empty() {
    final device = ref.watch(selectedDeviceProvider);
    final all = ref.watch(benchmarkDisplayProvider).items;
    final mine = [
      for (final e in all)
        if (device == allDevicesValue || e.deviceId == device) e,
    ];
    if (mine.isNotEmpty) {
      return NoMatchState(
        title: 'No benchmarks match',
        subtitle: 'The search hides every benchmark from this device.',
        fixes: [
          (
            drops: '"${_search.text}"',
            label: S.of(context).consoleClearSearch,
            count: mine.length,
            apply: () {
              _search.clear();
              ref.read(benchmarkSearchProvider.notifier).set('');
            },
          ),
        ],
      );
    }
    if (device == null && all.isNotEmpty) return const NoDeviceHint();
    return EmptyStateWithPulse(
      icon: LucideIcons.timer,
      title: S.of(context).noBenchmarks,
      subtitle: S.of(context).useBenchmarkSdk,
    );
  }

  @override
  Widget build(BuildContext context) {
    final entries = ref.watch(filteredBenchmarkEntriesProvider);
    final stats = ref.watch(benchmarkStatsProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isTop = ref.watch(scrollDirectionProvider) == ScrollDirection.top;

    final selected = _selectedId != null
        ? entries.where((e) => e.id == _selectedId).firstOrNull
        : null;

    // Clear selection if entry was removed
    if (_selectedId != null && selected == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _selectedId = null);
      });
    }

    return Column(
      children: [
        // Toolbar
        _Toolbar(
          count: entries.length,
          isDark: isDark,
          search: _search,
          actions: ListActions(
            following: following,
            onToggleFollowing: toggleFollowing,
            clearTooltip: S.of(context).clearAll,
            onClear: () {
              ref.read(benchmarkEntriesProvider.notifier).clear();
              setState(() => _selectedId = null);
            },
          ),
        ),
        // Stats row
        if (entries.isNotEmpty)
          _StatsBar(stats: stats, isDark: isDark),
        // Content
        Expanded(
          child: entries.isEmpty
              ? _empty()
              : Stack(
                  children: [
                    Row(
                  children: [
                    // List
                    Expanded(
                      flex: selected != null ? 4 : 1,
                      child: followingList(
                        ListView.builder(
                          controller: listController,
                          reverse: isTop,
                          itemCount: entries.length,
                          itemExtent: 56,
                          itemBuilder: (context, index) {
                            final entry = entries[index];
                            final isSelected = _selectedId == entry.id;
                            return _BenchmarkRow(
                              key: ValueKey(entry.id),
                              entry: entry,
                              isSelected: isSelected,
                              isDark: isDark,
                              onTap: () {
                                if (!isSelected) holdStill();
                                setState(() => _selectedId =
                                    isSelected ? null : entry.id);
                              },
                            );
                          },
                        ),
                      ),
                    ),
                    // Detail
                    if (selected != null) ...[
                      VerticalDivider(
                        width: 1,
                        color: isDark
                            ? Colors.white.withValues(alpha: 0.06)
                            : Colors.black.withValues(alpha: 0.08),
                      ),
                      Expanded(
                        flex: 5,
                        child: BenchmarkDetail(
                          key: ValueKey(selected.id),
                          entry: selected,
                          isDark: isDark,
                          onClose: () =>
                              setState(() => _selectedId = null),
                        ),
                      ),
                    ],
                  ],
                    ),
                    PositionedJumpToLatestFab(
                      scrollController: listController,
                      reversed: isTop,
                    ),
                  ],
                ),
        ),
      ],
    );
  }
}

// ═══════════════════════════════════════════════
// Toolbar
// ═══════════════════════════════════════════════

class _Toolbar extends ConsumerWidget {
  final int count;
  final bool isDark;
  final TextEditingController search;
  final Widget actions;

  const _Toolbar({
    required this.count,
    required this.isDark,
    required this.search,
    required this.actions,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: isDark ? ColorTokens.darkBackground : Colors.white,
        border: Border(
          bottom: BorderSide(
            color: isDark
                ? Colors.white.withValues(alpha: 0.06)
                : Colors.black.withValues(alpha: 0.08),
          ),
        ),
      ),
      child: Row(
        children: [
          Icon(LucideIcons.timer, size: 15, color: ColorTokens.secondary),
          const SizedBox(width: 8),
          Text(
            'Benchmarks',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: isDark ? Colors.white : Colors.black87,
            ),
          ),
          const PageGuideButton(route: '/benchmark'),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: ColorTokens.secondary.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              '$count',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: ColorTokens.secondary,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: SizedBox(
              height: 30,
              child: SearchField(
                controller: search,
                hintText: S.of(context).searchBenchmarks,
                onChanged: (v) =>
                    ref.read(benchmarkSearchProvider.notifier).set(v),
              ),
            ),
          ),
          const SizedBox(width: 12),
          actions,
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════
// Stats Bar
// ═══════════════════════════════════════════════

class _StatsBar extends StatelessWidget {
  final BenchmarkStats stats;
  final bool isDark;

  const _StatsBar({required this.stats, required this.isDark});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: isDark ? ColorTokens.darkSurface : ColorTokens.lightSurface,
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
          _StatChip(
              label: S.of(context).total, value: '${stats.total}', color: ColorTokens.mutedText(context)),
          const SizedBox(width: 16),
          _StatChip(
            label: S.of(context).avg,
            value: formatDuration(stats.avgDuration.toInt()),
            color: ColorTokens.secondary,
          ),
          const SizedBox(width: 16),
          _StatChip(
            label: S.of(context).min,
            value: formatDuration(stats.minDuration.toInt()),
            color: ColorTokens.success,
          ),
          const SizedBox(width: 16),
          _StatChip(
            label: S.of(context).max,
            value: formatDuration(stats.maxDuration.toInt()),
            color: benchmarkDurationColor(stats.maxDuration),
          ),
          const SizedBox(width: 16),
          _StatChip(
            label: S.of(context).p50,
            value: formatDuration(stats.p50Duration.toInt()),
            color: benchmarkDurationColor(stats.p50Duration),
          ),
        ],
      ),
    );
  }
}

class _StatChip extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const _StatChip({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 10, color: ColorTokens.mutedText(context)),
        ),
        const SizedBox(width: 4),
        Text(
          value,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            fontFamily: AppConstants.monoFontFamily,
            color: isDark ? color.withValues(alpha: 0.9) : color,
          ),
        ),
      ],
    );
  }
}

// ═══════════════════════════════════════════════
// Benchmark Row
// ═══════════════════════════════════════════════

class _BenchmarkRow extends StatelessWidget {
  final BenchmarkEntry entry;
  final bool isSelected;
  final bool isDark;
  final VoidCallback onTap;

  const _BenchmarkRow({
    super.key,
    required this.entry,
    required this.isSelected,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final time = DateFormat('HH:mm:ss.SSS')
        .format(DateTime.fromMillisecondsSinceEpoch(entry.startTime));
    final duration = entry.duration;
    final durationColor = duration != null ? benchmarkDurationColor(duration.toDouble()) : Colors.grey;

    return FocusableTap(
      onTap: onTap,
      radius: 0,
      child: Container(
        height: 56,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: isSelected
              ? (isDark
                  ? ColorTokens.secondary.withValues(alpha: 0.1)
                  : ColorTokens.secondary.withValues(alpha: 0.06))
              : null,
          border: Border(
            bottom: BorderSide(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.04)
                  : Colors.black.withValues(alpha: 0.04),
            ),
            left: isSelected
                ? BorderSide(color: ColorTokens.secondary, width: 2)
                : BorderSide.none,
          ),
        ),
        child: Row(
          children: [
            // Timer icon
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: durationColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Icon(LucideIcons.timer, size: 14, color: durationColor),
            ),
            const SizedBox(width: 10),
            // Title + time
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.title,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: isDark ? ColorTokens.lightBackground : Colors.black87,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '$time  •  ${entry.steps.length} steps',
                    style: TextStyle(
                      fontSize: 10,
                      fontFamily: AppConstants.monoFontFamily,
                      color: ColorTokens.mutedText(context),
                    ),
                  ),
                ],
              ),
            ),
            // Duration badge
            if (duration != null)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: durationColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  formatDuration(duration),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    fontFamily: AppConstants.monoFontFamily,
                    color: durationColor,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
