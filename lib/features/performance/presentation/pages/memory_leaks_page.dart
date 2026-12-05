import '../../../../core/theme/chrome_palette.dart';
import '../../../settings/presentation/tips/page_guide_button.dart';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import '../../../../l10n/generated/app_localizations.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../core/constants/app_constants.dart';

import '../../../../components/text/text_component.dart';
import '../../../../core/utils/ui/toast_utils.dart';
import '../../../../core/utils/scroll/smooth_scroll_controller.dart';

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
import '../../../../server/providers/server_providers.dart';
import '../../../console/presentation/empty/no_match_state.dart';
import '../../../console/presentation/header/list_actions.dart';
import '../../../../models/performance/performance_entry.dart';
import '../../provider/performance_providers.dart';

class MemoryLeaksPage extends ConsumerStatefulWidget {
  const MemoryLeaksPage({super.key});

  @override
  ConsumerState<MemoryLeaksPage> createState() => _MemoryLeaksPageState();
}

class _MemoryLeaksPageState extends ConsumerState<MemoryLeaksPage>
    with ListenWhileShown, FollowLatest {
  static const _path = '/memory-leaks';

  /// The picked leak, with the device selected when it was picked: picking
  /// another device, or Clear, drops it.
  (String?, MemoryLeakEntry)? _selection;
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    listenWhileShown(filteredMemoryLeakEntriesProvider, (_, _) => showNewest());
    PageHooks.closeDetail[_path] = () {
      if (_selection == null) return false;
      setState(() => _selection = null);
      return true;
    };
  }

  @override
  void dispose() {
    PageHooks.closeDetail.remove(_path);
    _search.dispose();
    super.dispose();
  }

  bool _matches(MemoryLeakEntry e, String query) =>
      query.isEmpty ||
      [
        e.objectName,
        e.detail,
        _leakTypeLabel(context, e.leakType),
      ].any((text) => text.toLowerCase().contains(query));

  void _clearSearch() {
    _search.clear();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final device = ref.watch(selectedDeviceProvider);
    final shows = ref.watch(shownDeviceProvider);
    final severity = ref.watch(memoryLeakFilterProvider);
    final isTop = ref.watch(scrollDirectionProvider) == ScrollDirection.top;
    final query = _search.text.trim().toLowerCase();
    final entries = [
      for (final e in ref.watch(filteredMemoryLeakEntriesProvider))
        if (_matches(e, query)) e,
    ];
    final mine = [
      for (final e in ref.watch(memoryLeakEntriesProvider))
        if (shows(e.deviceId)) e,
    ];
    final counts = {
      for (final s in MemoryLeakSeverity.values)
        s: mine.where((e) => e.severity == s).length,
    };
    if (_selection case (final pickedOn, _) when pickedOn != device) {
      _selection = null;
    }
    final selectedEntry = _selection?.$2;

    return Column(
      children: [
        _Toolbar(
          isDark: isDark,
          counts: counts,
          severity: severity,
          onSeverity: (s) => ref
              .read(memoryLeakFilterProvider.notifier)
              .set(severity == s ? null : s),
          search: _search,
          onSearch: (_) => setState(() {}),
          actions: ListActions(
            following: following,
            onToggleFollowing: toggleFollowing,
            clearTooltip: S.of(context).clear,
            onClear: () {
              ref.read(memoryLeakEntriesProvider.notifier).clear();
              setState(() => _selection = null);
            },
          ),
        ),
        Expanded(
          child: entries.isEmpty
              ? _empty(mine, severity, query, device)
              : Stack(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: followingList(
                            _LeakList(
                              entries: entries,
                              selectedEntry: selectedEntry,
                              isDark: isDark,
                              reverse: isTop,
                              onSelect: (e) {
                                holdStill();
                                setState(() => _selection = (device, e));
                              },
                              controller: listController,
                            ),
                          ),
                        ),
                        if (selectedEntry != null)
                          Container(width: 1, color: theme.dividerColor),
                        if (selectedEntry != null)
                          Expanded(
                            flex: 3,
                            child: _LeakDetail(
                              // Force state recreation on entry change so the
                              // scroll position resets to the top instead of
                              // staying wherever the previous leak was
                              // scrolled to.
                              key: ValueKey(selectedEntry.id),
                              entry: selectedEntry,
                              isDark: isDark,
                            ),
                          ),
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

  /// No rows: a filter hides them, no device is picked, or none came.
  Widget _empty(
    List<MemoryLeakEntry> mine,
    MemoryLeakSeverity? severity,
    String query,
    String? device,
  ) {
    if (mine.isNotEmpty) {
      void showAll() => ref.read(memoryLeakFilterProvider.notifier).set(null);
      final withAll = mine.where((e) => _matches(e, query)).length;
      final withoutSearch = mine
          .where((e) => severity == null || e.severity == severity)
          .length;
      return NoMatchState(
        title: S.of(context).leaksNoMatchTitle,
        subtitle: S.of(context).leaksNoMatchSubtitle,
        fixes: [
          if (severity != null && withAll > 0)
            (
              drops: _severityLabel(context, severity).toUpperCase(),
              label: S.of(context).leaksShowEverySeverity,
              count: withAll,
              apply: showAll,
            ),
          if (query.isNotEmpty && withoutSearch > 0)
            (
              drops: '"${_search.text}"',
              label: S.of(context).consoleClearSearch,
              count: withoutSearch,
              apply: _clearSearch,
            ),
          if (withAll == 0 && withoutSearch == 0)
            (
              drops: S.of(context).consoleResetFilters,
              label: S.of(context).consoleResetFilters,
              count: mine.length,
              apply: () {
                showAll();
                _clearSearch();
              },
            ),
        ],
      );
    }
    if (device == null && ref.watch(memoryLeakEntriesProvider).isNotEmpty) {
      return const NoDeviceHint();
    }
    return EmptyStateWithPulse(
      icon: LucideIcons.bug,
      title: S.of(context).noMemoryLeaksDetected,
      subtitle: S.of(context).connectAppToMonitorLeaks,
    );
  }
}

// ---- Toolbar ----

class _Toolbar extends StatelessWidget {
  final bool isDark;
  final Map<MemoryLeakSeverity, int> counts;

  /// The only severity shown, or null for all of them.
  final MemoryLeakSeverity? severity;
  final ValueChanged<MemoryLeakSeverity> onSeverity;
  final TextEditingController search;
  final ValueChanged<String> onSearch;
  final Widget actions;

  const _Toolbar({
    required this.isDark,
    required this.counts,
    required this.severity,
    required this.onSeverity,
    required this.search,
    required this.onSearch,
    required this.actions,
  });

  @override
  Widget build(BuildContext context) {
    Widget badge(MemoryLeakSeverity s, String label, Color color) => Tooltip(
      message: severity == s ? S.of(context).leaksShowEverySeverity : S.of(context).leaksShowOnly(label),
      child: FocusableTap(
        onTap: () => onSeverity(s),
        radius: 10,
        child: Opacity(
          opacity: severity == null || severity == s ? 1 : 0.4,
          child: _SeverityBadge(
            label: label,
            count: counts[s] ?? 0,
            color: color,
            isDark: isDark,
          ),
        ),
      ),
    );
    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: isDark ? ColorTokens.darkBackground : ColorTokens.lightSurface,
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
          Icon(LucideIcons.bug, size: 16, color: ColorTokens.primary),
          const SizedBox(width: 8),
          Text(
            S.of(context).memoryLeakDetection,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: isDark ? Colors.white : Colors.black87,
            ),
          ),
          const PageGuideButton(route: '/memory-leaks'),
          const SizedBox(width: 12),
          badge(
            MemoryLeakSeverity.critical,
            S.of(context).critical,
            ColorTokens.chartRed,
          ),
          const SizedBox(width: 6),
          badge(
            MemoryLeakSeverity.warning,
            S.of(context).warning,
            ColorTokens.chartAmber,
          ),
          const SizedBox(width: 6),
          badge(
            MemoryLeakSeverity.info,
            S.of(context).info,
            ColorTokens.chartBlue,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 220),
                child: SearchField(
                  controller: search,
                  hintText: S.of(context).leaksSearchHint,
                  onChanged: onSearch,
                ),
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

// ---- Severity Badge ----

class _SeverityBadge extends StatelessWidget {
  final String label;
  final int count;
  final Color color;
  final bool isDark;

  const _SeverityBadge({
    required this.label,
    required this.count,
    required this.color,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 4),
          Text(
            '$count',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

// ---- Leak List ----

class _LeakList extends StatelessWidget {
  final List<MemoryLeakEntry> entries;
  final MemoryLeakEntry? selectedEntry;
  final bool isDark;

  /// Newest on top: the axis flips, the order stays oldest first.
  final bool reverse;
  final ValueChanged<MemoryLeakEntry> onSelect;
  final ScrollController? controller;

  const _LeakList({
    required this.entries,
    required this.selectedEntry,
    required this.isDark,
    required this.reverse,
    required this.onSelect,
    this.controller,
  });

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      controller: controller,
      reverse: reverse,
      itemCount: entries.length,
      padding: const EdgeInsets.symmetric(vertical: 4),
      itemBuilder: (context, index) {
        final entry = entries[index];
        final isSelected = selectedEntry?.id == entry.id;

        return FocusableTap(
          key: ValueKey(entry.id),
          onTap: () => onSelect(entry),
          radius: 0,
          child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: isSelected
                    ? (isDark
                        ? Colors.white.withValues(alpha: 0.06)
                        : ColorTokens.primary.withValues(alpha: 0.06))
                    : Colors.transparent,
                border: Border(
                  left: BorderSide(
                    color: isSelected
                        ? ColorTokens.primary
                        : Colors.transparent,
                    width: 3,
                  ),
                  bottom: BorderSide(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.04)
                        : Colors.black.withValues(alpha: 0.04),
                  ),
                ),
              ),
              child: Row(
                children: [
                  _severityIcon(entry.severity),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          entry.objectName,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: isDark ? Colors.white : Colors.black87,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          entry.detail,
                          style: TextStyle(
                            fontSize: 11,
                            color: isDark ? Colors.white54 : ColorTokens.mutedTextLight,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      _leakTypeBadge(context, entry.leakType, isDark),
                      const SizedBox(height: 3),
                      Text(
                        DateFormat('HH:mm:ss').format(
                          DateTime.fromMillisecondsSinceEpoch(entry.timestamp),
                        ),
                        style: TextStyle(
                          fontSize: 10,
                          color: ColorTokens.mutedText(context),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
          ),
        );
      },
    );
  }

  Widget _severityIcon(MemoryLeakSeverity severity) {
    final color = _severityColor(severity);
    final icon = severity == MemoryLeakSeverity.critical
        ? LucideIcons.circleAlert
        : severity == MemoryLeakSeverity.warning
            ? LucideIcons.triangleAlert
            : LucideIcons.info;

    return Container(
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Icon(icon, size: 14, color: color),
    );
  }

  Widget _leakTypeBadge(BuildContext context, MemoryLeakType type, bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.06)
            : Colors.black.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        _leakTypeLabel(context, type),
        style: TextStyle(
          fontSize: 9,
          fontWeight: FontWeight.w600,
          color: isDark ? Colors.white54 : ColorTokens.mutedTextLight,
        ),
      ),
    );
  }
}

// ---- Leak Detail ----

class _LeakDetail extends StatefulWidget {
  final MemoryLeakEntry entry;
  final bool isDark;

  // `super.key` so the call site can pass `key: ValueKey(entry.id)` —
  // without it, Flutter reuses the same `_LeakDetailState` instance when
  // the parent rebuilds with a different `entry`, which leaves the
  // `_scrollController` stuck at whatever offset the previous leak was
  // scrolled to. With the key, switching leaks destroys + recreates the
  // state cleanly.
  const _LeakDetail({super.key, required this.entry, required this.isDark});

  @override
  State<_LeakDetail> createState() => _LeakDetailState();
}

class _LeakDetailState extends State<_LeakDetail> {
  final _contentKey = GlobalKey();
  final _scrollController = SmoothScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _takeScreenshot() async {
    try {
      final boundary = _contentKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary == null) return;
      final image = await boundary.toImage(pixelRatio: 2.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) return;
      final pngBytes = byteData.buffer.asUint8List();
      final fileName =
          'devconnect_leak_${DateTime.now().millisecondsSinceEpoch}.png';
      final location = await getSaveLocation(
        suggestedName: fileName,
        acceptedTypeGroups: [
          const XTypeGroup(label: 'PNG Image', extensions: ['png']),
        ],
      );
      if (location == null) return;
      await File(location.path).writeAsBytes(pngBytes);
      if (mounted) showScreenshotSavedToast(context, filePath: location.path);
    } catch (_) {
      if (mounted) showCopiedToast(context, label: S.of(context).screenshotFailed);
    }
  }


  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final isDark = widget.isDark;

    return Column(
      children: [
        // Header with screenshot + close
        Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: isDark ? ColorTokens.darkBackground : Colors.white,
          ),
          child: Row(
            children: [
              Icon(LucideIcons.bug, size: 14, color: _severityColor(entry.severity)),
              const SizedBox(width: 8),
              TextComponent(
                entry.objectName,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: _severityColor(entry.severity),
                ),
              ),
              const Spacer(),
              _severityTag(entry.severity),
              const SizedBox(width: 8),
              Tooltip(
                message: S.of(context).captureAsImage,
                child: IconButton(
                  icon: Icon(LucideIcons.camera,
                      size: 14, color: isDark ? Colors.grey[500] : Colors.grey[600]),
                  onPressed: _takeScreenshot,
                  splashRadius: 14,
                  constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                  padding: EdgeInsets.zero,
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        // Content
        Expanded(
          child: RepaintBoundary(
            key: _contentKey,
            child: SingleChildScrollView(
              controller: _scrollController,
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Header info
                  Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: _severityColor(entry.severity).withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          LucideIcons.bug,
                          size: 18,
                          color: _severityColor(entry.severity),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            TextComponent(
                              entry.objectName,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: isDark ? Colors.white : Colors.black87,
                              ),
                            ),
                            const SizedBox(height: 2),
                            TextComponent(
                              _leakTypeLabel(context, entry.leakType),
                              style: TextStyle(
                                fontSize: 11,
                                color: isDark ? Colors.white54 : ColorTokens.mutedTextLight,
                              ),
                            ),
                          ],
                        ),
                      ),
                      _severityTag(entry.severity),
                    ],
                  ),
                  const SizedBox(height: 16),
          // Info cards
          _DetailSection(
            title: S.of(context).detail,
            icon: LucideIcons.fileText,
            isDark: isDark,
            child: TextComponent(
              entry.detail,
              style: TextStyle(
                fontSize: 12,
                color: isDark ? Colors.white70 : Colors.black87,
                height: 1.5,
              ),
            ),
          ),
          if (entry.retainedSizeBytes != null) ...[
            const SizedBox(height: 12),
            _DetailSection(
              title: S.of(context).retainedSize,
              icon: LucideIcons.hardDrive,
              isDark: isDark,
              child: TextComponent(
                _formatBytes(entry.retainedSizeBytes!),
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: ColorTokens.chartRed,
                ),
              ),
            ),
          ],
          if (entry.stackTrace != null) ...[
            const SizedBox(height: 12),
            _DetailSection(
              title: S.of(context).stackTrace,
              icon: LucideIcons.layers,
              isDark: isDark,
              trailing: Tooltip(message: S.of(context).copy, child: GestureDetector(
                onTap: () {
                  Clipboard.setData(
                      ClipboardData(text: entry.stackTrace ?? ''));
                  showCopiedToast(context, label: S.of(context).stackTraceCopied);
                },
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: Icon(
                    LucideIcons.copy,
                    size: 13,
                    color: isDark ? Colors.white38 : Colors.black26,
                  ),
                ),
              )),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: isDark
                      ? ColorTokens.darkSurface
                      : ColorTokens.lightSurface,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: TextComponent(
                  entry.stackTrace!,
                  style: chromeMono(
                    context,
                    size: 11,
                    color: isDark ? Colors.white60 : Colors.black54,
                    weight: FontWeight.w400,
                  ).copyWith(height: 1.6),
                ),
              ),
            ),
          ],
          if (entry.metadata != null && entry.metadata!.isNotEmpty) ...[
            const SizedBox(height: 12),
            _DetailSection(
              title: S.of(context).metadata,
              icon: LucideIcons.braces,
              isDark: isDark,
              child: Column(
                children: entry.metadata!.entries.map((kv) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TextComponent(
                          kv.key,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color:
                                isDark ? Colors.white54 : ColorTokens.mutedTextLight,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextComponent(
                            '${kv.value}',
                            style: TextStyle(
                              fontSize: 11,
                              color:
                                  isDark ? Colors.white70 : Colors.black87,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
            ),
          ],
          const SizedBox(height: 12),
          _DetailSection(
            title: S.of(context).timestamp,
            icon: LucideIcons.clock,
            isDark: isDark,
            child: TextComponent(
              DateFormat('yyyy-MM-dd HH:mm:ss.SSS').format(
                DateTime.fromMillisecondsSinceEpoch(entry.timestamp),
              ),
              style: TextStyle(
                fontSize: 12,
                color: isDark ? Colors.white70 : Colors.black87,
              ),
            ),
          ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _severityTag(MemoryLeakSeverity severity) {
    final color = _severityColor(severity);
    final label = _severityLabel(context, severity).toUpperCase();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: color,
          letterSpacing: 0.5,
        ),
      ),
    );
  }

  String _formatBytes(int bytes) => AppConstants.formatBytes(bytes);
}

// ---- Detail Section ----

class _DetailSection extends StatelessWidget {
  final String title;
  final IconData icon;
  final bool isDark;
  final Widget child;
  final Widget? trailing;

  const _DetailSection({
    required this.title,
    required this.icon,
    required this.isDark,
    required this.child,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? ColorTokens.darkBackground : Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.06)
              : Colors.black.withValues(alpha: 0.06),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 13, color: isDark ? Colors.white38 : Colors.black26),
              const SizedBox(width: 6),
              Text(
                title,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: isDark ? Colors.white54 : ColorTokens.mutedTextLight,
                ),
              ),
              if (trailing != null) ...[
                const Spacer(),
                trailing!,
              ],
            ],
          ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }
}

// ---- Helpers ----

Color _severityColor(MemoryLeakSeverity severity) {
  switch (severity) {
    case MemoryLeakSeverity.critical:
      return ColorTokens.chartRed;
    case MemoryLeakSeverity.warning:
      return ColorTokens.chartAmber;
    case MemoryLeakSeverity.info:
      return ColorTokens.chartBlue;
  }
}

String _severityLabel(BuildContext context, MemoryLeakSeverity severity) {
  final loc = S.of(context);
  switch (severity) {
    case MemoryLeakSeverity.critical:
      return loc.critical;
    case MemoryLeakSeverity.warning:
      return loc.warning;
    case MemoryLeakSeverity.info:
      return loc.info;
  }
}

String _leakTypeLabel(BuildContext context, MemoryLeakType type) {
  switch (type) {
    case MemoryLeakType.undisposedController:
      return S.of(context).undisposedController;
    case MemoryLeakType.undisposedStream:
      return S.of(context).undisposedStream;
    case MemoryLeakType.undisposedTimer:
      return S.of(context).undisposedTimer;
    case MemoryLeakType.undisposedAnimationController:
      return S.of(context).undisposedAnimation;
    case MemoryLeakType.widgetLeak:
      return S.of(context).widgetLeak;
    case MemoryLeakType.growingCollection:
      return S.of(context).growingCollection;
    case MemoryLeakType.custom:
      return S.of(context).custom;
  }
}

// ---- Mini Button ----
