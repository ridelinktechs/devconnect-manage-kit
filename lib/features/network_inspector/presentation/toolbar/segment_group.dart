import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/chrome_palette.dart';
import '../../../settings/presentation/shared/focus_ring.dart';

/// A tray of [SegmentChip]s, as the toolbar's method, source and status
/// filters sit in, drawn like the page's segmented tabs.
class SegmentGroup extends StatelessWidget {
  final List<Widget> children;

  const SegmentGroup({super.key, required this.children});

  @override
  Widget build(BuildContext context) {
    final p = ChromePalette.of(context);
    return Container(
      height: 30,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: p.isDark
            ? Colors.white.withValues(alpha: 0.05)
            : Colors.black.withValues(alpha: 0.045),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: children),
    );
  }
}

/// One filter in a [SegmentGroup]. A pick, such as a method, rises on a
/// card with its label in [color] while it filters the list. A [toggle],
/// such as a source, rises with its [icon] in [color] while its requests
/// show, and drops to a muted eye-off while they're hidden.
class SegmentChip extends StatefulWidget {
  final String label;
  final bool isActive;

  /// Text-safe color: a raised pick's label, or a toggle's glyph.
  final Color color;
  final IconData? icon;
  final bool isMono;
  final bool toggle;
  final VoidCallback onTap;

  const SegmentChip({
    super.key,
    required this.label,
    required this.isActive,
    required this.color,
    this.icon,
    this.isMono = false,
    this.toggle = false,
    required this.onTap,
  });

  @override
  State<SegmentChip> createState() => _SegmentChipState();
}

class _SegmentChipState extends State<SegmentChip> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final p = ChromePalette.of(context);
    final on = widget.isActive;
    final ink = on
        ? (widget.toggle ? p.text : widget.color)
        : (_hover ? p.text : p.textMuted);
    final weight = on ? FontWeight.w600 : FontWeight.w500;
    final icon = widget.toggle && !on ? LucideIcons.eyeOff : widget.icon;
    return FocusRing(
      onTap: widget.onTap,
      radius: 7,
      selected: on,
      label: widget.label,
      onHover: (v) => setState(() => _hover = v),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        height: 24,
        padding: const EdgeInsets.symmetric(horizontal: 7),
        decoration: BoxDecoration(
          color: on
              ? (p.isDark ? Colors.white.withValues(alpha: 0.09) : p.pillActive)
              : (_hover ? p.hover : Colors.transparent),
          borderRadius: BorderRadius.circular(7),
          border: Border.all(
            color: on && p.isDark
                ? (widget.toggle
                      ? Colors.white.withValues(alpha: 0.06)
                      : widget.color.withValues(alpha: 0.4))
                : Colors.transparent,
          ),
          boxShadow: on && !p.isDark
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.07),
                    blurRadius: 3,
                    offset: const Offset(0, 1),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 12, color: on ? widget.color : p.textMuted),
              const SizedBox(width: 4),
            ],
            Text(
              widget.label,
              style:
                  (widget.isMono
                          ? chromeMono(
                              context,
                              size: 11,
                              color: ink,
                              weight: weight,
                            )
                          : DefaultTextStyle.of(context).style.copyWith(
                              fontSize: 11.5,
                              color: ink,
                              fontWeight: weight,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ))
                      .copyWith(height: 1.0),
            ),
          ],
        ),
      ),
    );
  }
}
