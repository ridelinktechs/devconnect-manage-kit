import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../components/inputs/search_field.dart';
import '../../../../components/misc/retention_hint.dart';
import '../../../../core/providers/retention_provider.dart';
import '../../../../core/theme/color_tokens.dart';
import '../../../../core/theme/theme_provider.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../settings/presentation/tips/page_guide_button.dart';
import '../../provider/state_providers.dart';
import '../event_row/state_change_tile.dart';
import 'icon_btn.dart';
import 'manager_filter_row.dart';

/// The State Inspector's title bar, laid out like the Console's: title and
/// change count, a chip per state library, the action filter and the
/// action group. The timeline's controls show only while its tab is open.
class Toolbar extends ConsumerWidget {
  final ValueNotifier<int> totalCount;

  /// The action filter's text, owned by the page so it survives tab
  /// switches.
  final TextEditingController searchController;
  final bool autoScroll;
  final VoidCallback onToggleAutoScroll;

  const Toolbar({
    super.key,
    required this.totalCount,
    required this.searchController,
    required this.autoScroll,
    required this.onToggleAutoScroll,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final tabs = DefaultTabController.of(context);
    final loc = S.of(context);
    final retention = ref.watch(retentionLimitProvider);
    final capped = ref.watch(stateChangesDisplayProvider);
    final isTop = ref.watch(scrollDirectionProvider) == ScrollDirection.top;

    return Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      color: isDark ? ColorTokens.darkBackground : Colors.white,
      child: Row(
        children: [
          const Icon(LucideIcons.layers, size: 16, color: ColorTokens.primary),
          const SizedBox(width: 8),
          Text(S.of(context).stateInspectorTitle, style: theme.textTheme.titleMedium),
          const PageGuideButton(route: '/state'),
          Expanded(
            child: ListenableBuilder(
              listenable: tabs,
              builder: (context, _) {
                if (tabs.index != 0) return const SizedBox.shrink();
                return Row(
                  children: [
                    const SizedBox(width: 8),
                    ValueListenableBuilder<int>(
                      valueListenable: totalCount,
                      builder: (_, count, _) => RetentionHint(
                        count: count,
                        total: capped.total,
                        limit: retention.limit,
                        limitLabel: retention.label,
                      ),
                    ),
                    const SizedBox(width: 16),
                    const Expanded(child: ManagerFilterRow()),
                    const SizedBox(width: 12),
                    SizedBox(
                      width: 220,
                      child: SearchField(
                        controller: searchController,
                        hintText: loc.filterActions,
                        onChanged: (v) =>
                            ref.read(stateSearchProvider.notifier).set(v),
                      ),
                    ),
                    const SizedBox(width: 12),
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
                            tooltip: loc.autoScroll,
                            isActive: autoScroll,
                            onTap: onToggleAutoScroll,
                          ),
                          const SizedBox(width: 2),
                          IconBtn(
                            icon: isTop
                                ? LucideIcons.arrowUpNarrowWide
                                : LucideIcons.arrowDownNarrowWide,
                            tooltip: isTop
                                ? loc.newestAtTop
                                : loc.newestAtBottom,
                            isActive: isTop,
                            onTap: () => ref
                                .read(scrollDirectionProvider.notifier)
                                .set(
                                  isTop
                                      ? ScrollDirection.bottom
                                      : ScrollDirection.top,
                                ),
                          ),
                          const SizedBox(width: 2),
                          const _RowStylePicker(),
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
                            tooltip: loc.clearAll,
                            isDanger: true,
                            onTap: () =>
                                ref.read(stateChangesProvider.notifier).clear(),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Picks the timeline's layout from a menu, as the Console's picker does.
class _RowStylePicker extends ConsumerWidget {
  const _RowStylePicker();

  static const _styles = [
    (LucideIcons.tags, 'A'),
    (LucideIcons.panelLeft, 'B'),
    (LucideIcons.rows3, 'C'),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = ref.watch(stateRowStyleProvider);
    return MenuAnchor(
      menuChildren: [
        for (final (i, (icon, label)) in _styles.indexed)
          MenuItemButton(
            leadingIcon: Icon(icon, size: 14),
            trailingIcon: i == style
                ? const Icon(LucideIcons.check, size: 14)
                : null,
            onPressed: () => ref.read(stateRowStyleProvider.notifier).set(i),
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
