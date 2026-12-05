import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/providers/tab_visibility_provider.dart';
import '../../core/routes/page_hooks.dart';
import '../../core/theme/color_tokens.dart';
import '../../core/theme/theme_provider.dart';
import '../../core/utils/scroll/smooth_scroll_controller.dart';
import '../../features/breakpoints/provider/breakpoint_providers.dart';
import '../../l10n/generated/app_localizations.dart';
import '../../server/providers/server_providers.dart';
import '../inputs/focusable_tap.dart';

class SidebarItem {
  final String Function(S loc) label;
  final IconData icon;
  final String routePath;

  SidebarItem({
    required this.label,
    required this.icon,
    required this.routePath,
  });
}

final sidebarItems = [
  SidebarItem(
    label: (loc) => loc.shellNavAll,
    icon: LucideIcons.layoutDashboard,
    routePath: '/all',
  ),
  SidebarItem(
    label: (loc) => loc.shellNavConsole,
    icon: LucideIcons.terminal,
    routePath: '/console',
  ),
  SidebarItem(
    label: (loc) => loc.network,
    icon: LucideIcons.globe,
    routePath: '/network',
  ),
  SidebarItem(
    label: (loc) => loc.state,
    icon: LucideIcons.layers,
    routePath: '/state',
  ),
  SidebarItem(
    label: (loc) => loc.storage,
    icon: LucideIcons.database,
    routePath: '/storage',
  ),
  SidebarItem(
    label: (loc) => loc.shellNavDatabase,
    icon: LucideIcons.hardDrive,
    routePath: '/database',
  ),
  SidebarItem(
    label: (loc) => loc.shellNavPerf,
    icon: LucideIcons.gauge,
    routePath: '/performance',
  ),
  SidebarItem(
    label: (loc) => loc.shellNavLeaks,
    icon: LucideIcons.bug,
    routePath: '/memory-leaks',
  ),
  SidebarItem(
    label: (loc) => loc.shellNavBench,
    icon: LucideIcons.timer,
    routePath: '/benchmark',
  ),
  SidebarItem(
    label: (loc) => loc.errors,
    icon: LucideIcons.alertTriangle,
    routePath: '/errors',
  ),
  SidebarItem(
    label: (loc) => loc.tabDisplay,
    icon: LucideIcons.eye,
    routePath: '/display',
  ),
  SidebarItem(
    label: (loc) => loc.shellNavAsync,
    icon: LucideIcons.workflow,
    routePath: '/async',
  ),
  SidebarItem(
    label: (loc) => loc.layoutTitle,
    icon: LucideIcons.scanSearch,
    routePath: '/layout',
  ),
  SidebarItem(
    label: (loc) => loc.shellNavCommands,
    icon: LucideIcons.squareTerminal,
    routePath: '/commands',
  ),
  SidebarItem(
    label: (loc) => loc.shellNavMock,
    icon: LucideIcons.server,
    routePath: '/mock-server',
  ),
  SidebarItem(
    label: (loc) => loc.history,
    icon: LucideIcons.history,
    routePath: '/history',
  ),
  SidebarItem(
    label: (loc) => loc.settings,
    icon: LucideIcons.settings,
    routePath: '/settings',
  ),
];

/// The indexes in [sidebarItems] of the pages that are switched on, in
/// sidebar order: ⌘1–⌘9 go to the first nine.
List<int> shownSidebarIndexes(Set<TabKey> enabledTabs) => [
  for (var i = 0; i < sidebarItems.length; i++)
    if (isTabEnabled(enabledTabs, sidebarItems[i].routePath)) i,
];

/// [item]'s tooltip: its label, and its ⌘ shortcut when it has one.
String _tooltip(S loc, SidebarItem item, List<int> shown) {
  final n = shown.indexOf(sidebarItems.indexOf(item)) + 1;
  final label = item.label(loc);
  return n >= 1 && n <= 9 ? '$label  ${commandLabel('$n')}' : label;
}

class Sidebar extends ConsumerStatefulWidget {
  final int selectedIndex;
  final ValueChanged<int> onItemSelected;

  const Sidebar({
    super.key,
    required this.selectedIndex,
    required this.onItemSelected,
  });

  @override
  ConsumerState<Sidebar> createState() => _SidebarState();
}

class _SidebarState extends ConsumerState<Sidebar> {
  final _scrollController = SmoothScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ref = this.ref;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final devices = ref.watch(connectedDevicesProvider);
    final isCollapsed = ref.watch(sidebarCollapsedProvider);
    final enabledTabs = ref.watch(tabVisibilityProvider);
    final shown = shownSidebarIndexes(enabledTabs);
    final pausedHits = ref.watch(
      breakpointHitsProvider.select((hits) => hits.length),
    );
    int badgeOf(SidebarItem item) =>
        item.routePath == '/network' ? pausedHits : 0;

    if (isCollapsed) {
      return _CollapsedSidebar(
        isDark: isDark,
        shown: shown,
        selectedIndex: widget.selectedIndex,
        badgeOf: badgeOf,
        onSelect: widget.onItemSelected,
        onExpand: () =>
            ref.read(sidebarCollapsedProvider.notifier).set(false),
      );
    }

    final selectedIndex = widget.selectedIndex;

    return Container(
      width: 68,
      decoration: BoxDecoration(
        color: isDark ? ColorTokens.darkSurface : const Color(0xFFFFFFFF),
        border: Border(
          right: BorderSide(
            color: theme.dividerColor,
            width: 1,
          ),
        ),
      ),
      child: Column(
        children: [
          const SizedBox(height: 64),
          // Logo
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [ColorTokens.primary, ColorTokens.secondary],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(10),
              boxShadow: [
                BoxShadow(
                  color: ColorTokens.primary.withValues(alpha: 0.3),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Center(
              child: CustomPaint(
                size: const Size(22, 22),
                painter: _ConnectionHubPainter(),
              ),
            ),
          ),
          const SizedBox(height: 8),
          // Connection indicator
          _ConnectionBadge(deviceCount: devices.length),
          const SizedBox(height: 16),
          const Divider(height: 1, indent: 12, endIndent: 12),
          const SizedBox(height: 8),
          // Navigation items
          Expanded(
            child: ListView.builder(
              controller: _scrollController,
              itemCount: sidebarItems.length,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              itemBuilder: (context, index) {
                final item = sidebarItems[index];
                return _SidebarButton(
                  icon: item.icon,
                  label: item.label(S.of(context)),
                  tooltip: _tooltip(S.of(context), item, shown),
                  badge: badgeOf(item),
                  isSelected: index == selectedIndex,
                  isLocked: !shown.contains(index),
                  onTap: () => widget.onItemSelected(index),
                );
              },
            ),
          ),
          const SizedBox(height: 4),
          // Theme toggle
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: _SidebarButton(
              icon: isDark ? LucideIcons.sun : LucideIcons.moon,
              label: isDark ? S.of(context).light : S.of(context).dark,
              isSelected: false,
              onTap: () => ref.read(themeModeProvider.notifier).toggle(),
            ),
          ),
          // Collapse sidebar
          Padding(
            padding: const EdgeInsets.only(bottom: 8, left: 8, right: 8),
            child: _CollapseExpandButton(
              icon: LucideIcons.panelLeftClose,
              tooltip: S.of(context).shellCollapseSidebar,
              isDark: isDark,
              onTap: () =>
                  ref.read(sidebarCollapsedProvider.notifier).set(true),
            ),
          ),
          const SizedBox(height: 4),
        ],
      ),
    );
  }
}

/// The narrow rail: Expand, then an icon for every page that is switched
/// on, so pages stay one click away at any window width.
class _CollapsedSidebar extends StatelessWidget {
  final bool isDark;
  final List<int> shown;
  final int selectedIndex;
  final int Function(SidebarItem) badgeOf;
  final ValueChanged<int> onSelect;
  final VoidCallback onExpand;

  const _CollapsedSidebar({
    required this.isDark,
    required this.shown,
    required this.selectedIndex,
    required this.badgeOf,
    required this.onSelect,
    required this.onExpand,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 36,
      decoration: BoxDecoration(
        color: isDark ? ColorTokens.darkSurface : Colors.white,
        border: Border(
          right: BorderSide(
            color: Theme.of(context).dividerColor,
            width: 1,
          ),
        ),
      ),
      child: Column(
        children: [
          const SizedBox(height: 64),
          _CollapseExpandButton(
            icon: LucideIcons.panelLeftOpen,
            tooltip: S.of(context).shellExpandSidebar,
            isDark: isDark,
            onTap: onExpand,
          ),
          const SizedBox(height: 6),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(bottom: 8),
              children: [
                for (final index in shown)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Center(
                      child: _RailButton(
                        item: sidebarItems[index],
                        tooltip: _tooltip(S.of(context), sidebarItems[index], shown),
                        badge: badgeOf(sidebarItems[index]),
                        isSelected: index == selectedIndex,
                        isDark: isDark,
                        onTap: () => onSelect(index),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One page's icon on the collapsed rail.
class _RailButton extends StatelessWidget {
  final SidebarItem item;
  final String tooltip;
  final int badge;
  final bool isSelected;
  final bool isDark;
  final VoidCallback onTap;

  const _RailButton({
    required this.item,
    required this.tooltip,
    required this.badge,
    required this.isSelected,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      preferBelow: false,
      child: FocusableTap(
        onTap: onTap,
        radius: 6,
        child: Container(
          width: 28,
          height: 28,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: isSelected
                ? ColorTokens.primary.withValues(alpha: 0.15)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
          ),
          child: _Badged(
            count: badge,
            child: Icon(
              item.icon,
              size: 15,
              color: isSelected
                  ? ColorTokens.primary
                  : isDark
                      ? const Color(0xFF8B949E)
                      : const Color(0xFF656D76),
            ),
          ),
        ),
      ),
    );
  }
}

/// [child] with a red [count] bubble at its top-right while it's above 0.
class _Badged extends StatelessWidget {
  final int count;
  final Widget child;

  const _Badged({required this.count, required this.child});

  @override
  Widget build(BuildContext context) {
    if (count <= 0) return child;
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        child,
        Positioned(
          top: -1,
          right: -2,
          child: Container(
            constraints: const BoxConstraints(minWidth: 14),
            padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
            decoration: BoxDecoration(
              color: ColorTokens.error,
              borderRadius: BorderRadius.circular(7),
            ),
            child: Text(
              count > 99 ? '99+' : '$count',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 8.5,
                height: 1.2,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _CollapseExpandButton extends StatefulWidget {
  final IconData icon;
  final String tooltip;
  final bool isDark;
  final VoidCallback onTap;

  const _CollapseExpandButton({
    required this.icon,
    required this.tooltip,
    required this.isDark,
    required this.onTap,
  });

  @override
  State<_CollapseExpandButton> createState() => _CollapseExpandButtonState();
}

class _CollapseExpandButtonState extends State<_CollapseExpandButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: widget.onTap,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: Tooltip(
          message: widget.tooltip,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: _hovered
                  ? (widget.isDark
                      ? Colors.white.withValues(alpha: 0.1)
                      : Colors.black.withValues(alpha: 0.06))
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: _hovered
                    ? (widget.isDark
                        ? Colors.white.withValues(alpha: 0.15)
                        : Colors.black.withValues(alpha: 0.1))
                    : (widget.isDark
                        ? Colors.white.withValues(alpha: 0.08)
                        : Colors.black.withValues(alpha: 0.06)),
              ),
            ),
            child: Icon(
              widget.icon,
              size: 14,
              color: _hovered
                  ? (widget.isDark ? Colors.white70 : Colors.black54)
                  : ColorTokens.mutedText(context),
            ),
          ),
        ),
      ),
    );
  }
}

class _SidebarButton extends StatefulWidget {
  final IconData icon;
  final String label;
  final String? tooltip;
  final int badge;
  final bool isSelected;
  final bool isLocked;
  final VoidCallback onTap;

  const _SidebarButton({
    required this.icon,
    required this.label,
    this.tooltip,
    this.badge = 0,
    required this.isSelected,
    this.isLocked = false,
    required this.onTap,
  });

  @override
  State<_SidebarButton> createState() => _SidebarButtonState();
}

class _SidebarButtonState extends State<_SidebarButton> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    Color bgColor;
    if (widget.isSelected) {
      bgColor = ColorTokens.primary.withValues(alpha: 0.15);
    } else if (_isHovered) {
      bgColor = isDark
          ? Colors.white.withValues(alpha: 0.05)
          : Colors.black.withValues(alpha: 0.04);
    } else {
      bgColor = Colors.transparent;
    }

    final iconColor = widget.isSelected
        ? ColorTokens.primary
        : isDark
            ? const Color(0xFF8B949E)
            : const Color(0xFF656D76);

    final button = Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: MouseRegion(
        onEnter: (_) => setState(() => _isHovered = true),
        onExit: (_) => setState(() => _isHovered = false),
        child: FocusableTap(
          onTap: widget.onTap,
          radius: 10,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            width: 52,
            height: 46,
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.circular(10),
              border: widget.isSelected
                  ? Border.all(
                      color: ColorTokens.primary.withValues(alpha: 0.3),
                      width: 1,
                    )
                  : null,
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              // Size to natural content height instead of stretching to
              // fill the 46px container. With `max` the column tried to
              // occupy the full 46px and pushed the 2px gap + text label
              // past the bottom edge by exactly 2px on this particular
              // font/locale combination.
              mainAxisSize: MainAxisSize.min,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    _Badged(
                      count: widget.badge,
                      child: Icon(widget.icon, size: 20, color: iconColor),
                    ),
                    if (widget.isLocked)
                      Positioned(
                        right: -6,
                        bottom: -4,
                        child: Icon(
                          LucideIcons.lock,
                          size: 9,
                          color: ColorTokens.mutedText(context),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 2),
                // FittedBox shrinks the label to fit if the localised
                // string is wider than the 52px column. Without it, the
                // Text's intrinsic line-height pushes the column past the
                // 46px container by 2px on this font.
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    widget.label,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 9,
                      fontWeight: widget.isSelected
                          ? FontWeight.w600
                          : FontWeight.w400,
                      color: widget.isLocked
                          ? Colors.grey[600]
                          : iconColor,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final tooltip = widget.tooltip;
    return tooltip == null
        ? button
        : Tooltip(message: tooltip, preferBelow: false, child: button);
  }
}

class _ConnectionBadge extends StatelessWidget {
  final int deviceCount;

  const _ConnectionBadge({required this.deviceCount});

  @override
  Widget build(BuildContext context) {
    final isConnected = deviceCount > 0;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: isConnected
            ? ColorTokens.success.withValues(alpha: 0.15)
            : Colors.grey.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: isConnected ? ColorTokens.success : Colors.grey,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 3),
          Text(
            '$deviceCount',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: isConnected ? ColorTokens.success : Colors.grey,
            ),
          ),
        ],
      ),
    );
  }
}

class _ConnectionHubPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final hubR = size.width * 0.22;
    final nodeR = size.width * 0.1;
    final nodeDist = size.width * 0.4;

    final linePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.85)
      ..strokeWidth = size.width * 0.06
      ..strokeCap = StrokeCap.round;

    final nodePaint = Paint()..color = Colors.white;
    final hubPaint = Paint()..color = Colors.white;
    final innerPaint = Paint()..color = const Color(0xFF14A096);

    // 3 connection lines
    const angles = [-0.5236, 1.5708, 3.6652]; // -30°, 90°, 210° in radians
    for (final a in angles) {
      final nx = cx + nodeDist * _cos(a);
      final ny = cy + nodeDist * _sin(a);
      canvas.drawLine(Offset(cx, cy), Offset(nx, ny), linePaint);
    }

    // Outer nodes
    for (final a in angles) {
      final nx = cx + nodeDist * _cos(a);
      final ny = cy + nodeDist * _sin(a);
      canvas.drawCircle(Offset(nx, ny), nodeR, nodePaint);
    }

    // Center hub
    canvas.drawCircle(Offset(cx, cy), hubR, hubPaint);
    canvas.drawCircle(Offset(cx, cy), hubR * 0.5, innerPaint);
  }

  double _cos(double rad) => rad == 1.5708 ? 0.0 : (rad == -0.5236 ? 0.866 : -0.866);
  double _sin(double rad) => rad == 1.5708 ? 1.0 : (rad == -0.5236 ? -0.5 : -0.5);

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
