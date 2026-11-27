import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/theme_provider.dart';
import '../../../../l10n/generated/app_localizations.dart';
import 'icon_btn.dart';

/// A list page's action group as the Console has it: auto-scroll, newest
/// first or last (the app-wide order) and clear.
class ListActions extends ConsumerWidget {
  final bool following;
  final VoidCallback onToggleFollowing;
  final String clearTooltip;
  final VoidCallback onClear;

  const ListActions({
    super.key,
    required this.following,
    required this.onToggleFollowing,
    required this.clearTooltip,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final s = S.of(context);
    final isTop = ref.watch(scrollDirectionProvider) == ScrollDirection.top;
    final line = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.black.withValues(alpha: 0.08);
    return Container(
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
            tooltip: s.autoScroll,
            isActive: following,
            onTap: onToggleFollowing,
          ),
          const SizedBox(width: 2),
          IconBtn(
            icon: isTop
                ? LucideIcons.arrowUpNarrowWide
                : LucideIcons.arrowDownNarrowWide,
            tooltip: isTop ? s.newestFirst : s.oldestFirst,
            isActive: isTop,
            onTap: () => ref
                .read(scrollDirectionProvider.notifier)
                .set(isTop ? ScrollDirection.bottom : ScrollDirection.top),
          ),
          const SizedBox(width: 2),
          Container(width: 1, height: 18, color: line),
          const SizedBox(width: 2),
          IconBtn(
            icon: LucideIcons.trash2,
            tooltip: clearTooltip,
            isDanger: true,
            onTap: onClear,
          ),
        ],
      ),
    );
  }
}
