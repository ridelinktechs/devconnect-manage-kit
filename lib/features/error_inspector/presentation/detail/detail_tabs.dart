import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../components/layout/segmented_tab_bar.dart';
import '../../../../core/preferences/stored_style.dart';
import '../../../../core/theme/chrome_palette.dart';
import '../../../../core/theme/color_tokens.dart';
import '../../../../l10n/generated/app_localizations.dart';

/// Which layout the Error detail panel's tabs use: 0 a tray of tabs with
/// their glyphs, 1 underline tabs across the panel, 2 a rail down the left.
final errorDetailTabStyleProvider = NotifierProvider<ErrorDetailTabStyle, int>(
  ErrorDetailTabStyle.new,
);

/// The layout picked for the Error detail panel's tabs; see
/// [errorDetailTabStyleProvider].
class ErrorDetailTabStyle extends StoredStyle {
  @override
  String get key => 'errorDetailTabStyle';

  @override
  int get count => 3;
}

/// The Error detail panel's tabs above [content], or beside it as a rail,
/// laid out as [errorDetailTabStyleProvider] says.
class ErrorDetailTabs extends ConsumerWidget {
  final TabController controller;
  final List<SegmentedTab> tabs;
  final Widget content;

  const ErrorDetailTabs({
    super.key,
    required this.controller,
    required this.tabs,
    required this.content,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = ref.watch(errorDetailTabStyleProvider);
    return switch (style) {
      1 => Column(
        children: [
          _UnderlineTabs(controller: controller, tabs: tabs),
          Expanded(child: content),
        ],
      ),
      2 => Row(
        children: [
          _TabRail(controller: controller, tabs: tabs),
          Expanded(child: content),
        ],
      ),
      _ => Column(
        children: [
          SegmentedTabBar(controller: controller, tabs: tabs),
          Expanded(child: content),
        ],
      ),
    };
  }
}

/// Picks the detail tabs' layout from a menu, as the Console's and the
/// State Inspector's pickers do.
class ErrorDetailTabStylePicker extends ConsumerWidget {
  const ErrorDetailTabStylePicker({super.key});

  static const _styles = [
    (LucideIcons.tags, 'A'),
    (LucideIcons.panelLeft, 'B'),
    (LucideIcons.rows3, 'C'),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = ref.watch(errorDetailTabStyleProvider);
    return MenuAnchor(
      menuChildren: [
        for (final (i, (icon, label)) in _styles.indexed)
          MenuItemButton(
            leadingIcon: Icon(icon, size: 14),
            trailingIcon: i == style
                ? const Icon(LucideIcons.check, size: 14)
                : null,
            onPressed: () =>
                ref.read(errorDetailTabStyleProvider.notifier).set(i),
            child: Text(label),
          ),
      ],
      builder: (context, controller, _) => Tooltip(
        message: S.of(context).layoutTitle,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onTap: () =>
                controller.isOpen ? controller.close() : controller.open(),
            child: SizedBox(
              width: 30,
              height: 30,
              child: Icon(
                _styles[style].$1,
                size: 15,
                color: ColorTokens.mutedText(context),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Style B: tabs spread across the panel, the picked one underlined; the
/// underline glides with [TabController.animation].
class _UnderlineTabs extends StatelessWidget {
  final TabController controller;
  final List<SegmentedTab> tabs;

  const _UnderlineTabs({required this.controller, required this.tabs});

  @override
  Widget build(BuildContext context) {
    final p = ChromePalette.of(context);
    return Container(
      height: 40,
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: p.border)),
      ),
      child: ListenableBuilder(
        listenable: controller,
        builder: (context, _) => LayoutBuilder(
          builder: (context, box) {
            final width = box.maxWidth / tabs.length;
            return Stack(
              children: [
                Row(
                  children: [
                    for (final (i, tab) in tabs.indexed)
                      Expanded(
                        child: Center(
                          child: _TabButton(
                            tab: tab,
                            selected: i == controller.index,
                            onTap: () => controller.animateTo(i),
                          ),
                        ),
                      ),
                  ],
                ),
                AnimatedPositioned(
                  duration: controller.animationDuration > Duration.zero
                      ? const Duration(milliseconds: 250)
                      : Duration.zero,
                  curve: Curves.easeOutCubic,
                  left: controller.index * width,
                  bottom: 0,
                  width: width,
                  height: 2,
                  child: ColoredBox(color: ColorTokens.primary),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Style C: the tabs stacked down the left of the panel, the picked one on
/// a wash of the accent.
class _TabRail extends StatelessWidget {
  final TabController controller;
  final List<SegmentedTab> tabs;

  const _TabRail({required this.controller, required this.tabs});

  @override
  Widget build(BuildContext context) {
    final p = ChromePalette.of(context);
    return Container(
      width: 156,
      decoration: BoxDecoration(
        border: Border(right: BorderSide(color: p.border)),
      ),
      child: ListenableBuilder(
        listenable: controller,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.all(8),
          children: [
            for (final (i, tab) in tabs.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  height: 34,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: i == controller.index
                        ? ColorTokens.primary.withValues(
                            alpha: p.isDark ? 0.16 : 0.1,
                          )
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: _TabButton(
                      tab: tab,
                      selected: i == controller.index,
                      onTap: () => controller.animateTo(i),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// One tab's glyph and label; picked, both take the accent.
class _TabButton extends StatefulWidget {
  final SegmentedTab tab;
  final bool selected;
  final VoidCallback onTap;

  const _TabButton({
    required this.tab,
    required this.selected,
    required this.onTap,
  });

  @override
  State<_TabButton> createState() => _TabButtonState();
}

class _TabButtonState extends State<_TabButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final p = ChromePalette.of(context);
    final on = widget.selected;
    final fg = on ? ColorTokens.primary : (_hover ? p.text : p.textMuted);
    return Semantics(
      button: true,
      selected: on,
      label: widget.tab.label,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(widget.tab.icon, size: 14, color: fg),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  widget.tab.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: on ? FontWeight.w600 : FontWeight.w500,
                    color: fg,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
