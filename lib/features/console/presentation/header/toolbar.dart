import '../../../settings/presentation/tips/page_guide_button.dart';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../components/inputs/search_field.dart';
import '../../../../components/misc/retention_hint.dart';
import '../../../../core/theme/color_tokens.dart';
import '../../../../core/theme/theme_provider.dart';
import '../../../../core/utils/files/save_file.dart';
import '../../../../core/utils/ui/toast_utils.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../../core/providers/retention_provider.dart';
import '../../provider/console_providers.dart';
import '../event_row/log_entry_content.dart';
import 'icon_btn.dart';
import 'level_filter_row.dart';

/// Top toolbar of the Console page — title + count pill, level
/// filter chips (DEBUG/INFO/WARN/ERROR), search field, action group
/// (auto-scroll, sort direction, clear).
class Toolbar extends ConsumerWidget {
  final ValueNotifier<int> entryCount;

  /// The search box's text, owned by the page so it can clear it.
  final TextEditingController? searchController;
  final bool autoScroll;
  final VoidCallback onToggleAutoScroll;
  final VoidCallback onClear;

  const Toolbar({
    super.key,
    required this.entryCount,
    this.searchController,
    required this.autoScroll,
    required this.onToggleAutoScroll,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final retentionPreset = ref.watch(retentionLimitProvider);
    final retentionLimit = retentionPreset.limit;
    final retentionLabel = retentionPreset.label;
    final capped = ref.watch(consoleDisplayProvider);

    return Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: isDark ? ColorTokens.darkBackground : Colors.white,
      ),
      child: Row(
        children: [
          // Title section
          Icon(LucideIcons.terminal, size: 16, color: ColorTokens.primary),
          const SizedBox(width: 8),
          Text(S.of(context).consoleTitle, style: theme.textTheme.titleMedium),
          const PageGuideButton(route: '/console'),
          const SizedBox(width: 8),
          ValueListenableBuilder<int>(
            valueListenable: entryCount,
            builder: (_, count, _) {
              return RetentionHint(
                count: count,
                total: capped.total,
                limit: retentionLimit,
                limitLabel: retentionLabel,
              );
            },
          ),
          const SizedBox(width: 16),

          // Level filter chips
          const Expanded(child: LevelFilterRow()),
          const SizedBox(width: 12),

          // Search
          SizedBox(
            width: 220,
            child: SearchField(
              controller: searchController,
              hintText: S.of(context).searchLogs,
              onChanged: (value) {
                ref.read(consoleSearchProvider.notifier).set(value);
              },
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
                    final dir = ref.watch(scrollDirectionProvider);
                    final isTop = dir == ScrollDirection.top;
                    return IconBtn(
                      icon: isTop
                          ? LucideIcons.arrowUpNarrowWide
                          : LucideIcons.arrowDownNarrowWide,
                      tooltip: isTop ? S.of(context).newestFirst : S.of(context).oldestFirst,
                      isActive: isTop,
                      onTap: () =>
                          ref.read(scrollDirectionProvider.notifier).set(
                              isTop ? ScrollDirection.bottom : ScrollDirection.top),
                    );
                  },
                ),
                const SizedBox(width: 2),
                IconBtn(
                  icon: LucideIcons.listCollapse,
                  tooltip: S.of(context).consoleGroupRepeats,
                  isActive: ref.watch(consoleGroupRepeatsProvider),
                  onTap: () =>
                      ref.read(consoleGroupRepeatsProvider.notifier).toggle(),
                ),
                const SizedBox(width: 2),
                const _RowStylePicker(),
                const SizedBox(width: 2),
                MenuAnchor(
                  menuChildren: [
                    MenuItemButton(
                      onPressed: () => _exportLogs(context, ref, json: false),
                      child: Text(S.of(context).consoleExportText),
                    ),
                    MenuItemButton(
                      onPressed: () => _exportLogs(context, ref, json: true),
                      child: Text(S.of(context).consoleExportJson),
                    ),
                  ],
                  builder: (context, controller, _) => IconBtn(
                    icon: LucideIcons.fileDown,
                    tooltip: S.of(context).consoleExport,
                    onTap: () =>
                        controller.isOpen ? controller.close() : controller.open(),
                  ),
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
                  tooltip: S.of(context).clearConsole,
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

/// Picks the rows' layout from a menu, as the Network tab's A, B and C pick
/// its cards'.
class _RowStylePicker extends ConsumerWidget {
  const _RowStylePicker();

  static const _styles = [
    (LucideIcons.tags, 'A'),
    (LucideIcons.panelLeft, 'B'),
    (LucideIcons.rows3, 'C'),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = ref.watch(consoleRowStyleProvider);
    return MenuAnchor(
      menuChildren: [
        for (final (i, (icon, label)) in _styles.indexed)
          MenuItemButton(
            leadingIcon: Icon(icon, size: 14),
            trailingIcon: i == style
                ? const Icon(LucideIcons.check, size: 14)
                : null,
            onPressed: () => ref.read(consoleRowStyleProvider.notifier).set(i),
            child: Text(label),
          ),
      ],
      builder: (context, controller, _) => IconBtn(
        icon: _styles[style].$1,
        tooltip: S.of(context).layoutTitle,
        onTap: () => controller.isOpen ? controller.close() : controller.open(),
      ),
    );
  }
}

/// Saves the logs the list shows (current filters, repeats unfolded).
Future<void> _exportLogs(
  BuildContext context,
  WidgetRef ref, {
  required bool json,
}) async {
  final entries = ref.read(filteredConsoleEntriesProvider);
  if (entries.isEmpty) {
    showInfoToast(context, message: S.of(context).consoleNothingToExport);
    return;
  }
  await saveTextFile(
    context,
    suggestedName: exportFileName('logs', json ? 'json' : 'txt'),
    typeLabel: json ? 'JSON' : 'Text',
    extension: json ? 'json' : 'txt',
    content: json
        ? const JsonEncoder.withIndent(
            '  ',
          ).convert([for (final e in entries) e.toJson()])
        : formatLogsAsText(entries),
  );
}
