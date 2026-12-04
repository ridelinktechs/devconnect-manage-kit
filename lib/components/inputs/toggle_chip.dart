// Lucian UX/UI Prompt #019 · MIT License (c) 2026 Seokwoooo · https://lucianlabs.dev/uxui-prompt/#019
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/theme/chrome_palette.dart';
import '../../features/settings/presentation/shared/focus_ring.dart';

/// A filter that shows or hides one kind of thing in a list, such as a
/// state library or an error's platform, after the multi-select chip of
/// Lucian #019: it springs when pressed and eases between on and off. On,
/// it sits on a soft fill with its [icon] in [color]; off, it is only
/// outlined, with an eye-off glyph and quieter text. It always shows
/// [count], so turning one off never hides things silently.
class ToggleChip extends StatefulWidget {
  final IconData icon;

  /// The glyph's color while on; text-safe on the page.
  final Color color;
  final String label;
  final int count;
  final bool isActive;
  final String tooltip;
  final VoidCallback onTap;

  const ToggleChip({
    super.key,
    required this.icon,
    required this.color,
    required this.label,
    required this.count,
    required this.isActive,
    required this.tooltip,
    required this.onTap,
  });

  @override
  State<ToggleChip> createState() => _ToggleChipState();
}

class _ToggleChipState extends State<ToggleChip> {
  static const _ease = Cubic(0.2, 0.8, 0.2, 1);
  static const _spring = Cubic(0.34, 1.45, 0.64, 1);

  bool _hover = false;
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final p = ChromePalette.of(context);
    final on = widget.isActive;
    final base = DefaultTextStyle.of(context).style;
    final tray = p.isDark ? Colors.white : Colors.black;
    return Tooltip(
      message: widget.tooltip,
      child: Listener(
        onPointerDown: (_) => setState(() => _down = true),
        onPointerUp: (_) => setState(() => _down = false),
        onPointerCancel: (_) => setState(() => _down = false),
        child: AnimatedScale(
          scale: _down ? 0.94 : 1,
          duration: const Duration(milliseconds: 400),
          curve: _spring,
          child: FocusRing(
            onTap: widget.onTap,
            radius: 7,
            selected: on,
            label: '${widget.label} ${widget.count}',
            onHover: (v) => setState(() => _hover = v),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              curve: _ease,
              height: 26,
              padding: const EdgeInsets.only(left: 8, right: 9),
              decoration: BoxDecoration(
                color: on
                    ? tray.withValues(
                        alpha: (p.isDark ? 0.06 : 0.045) + (_hover ? 0.03 : 0),
                      )
                    : (_hover ? p.hover : Colors.transparent),
                borderRadius: BorderRadius.circular(7),
                border: Border.all(
                  color: on
                      ? Colors.transparent
                      : (_hover ? p.textMuted : p.border),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    switchInCurve: _ease,
                    switchOutCurve: _ease,
                    child: Icon(
                      on ? widget.icon : LucideIcons.eyeOff,
                      key: ValueKey(on),
                      size: 12.5,
                      color: on ? widget.color : p.textMuted,
                    ),
                  ),
                  const SizedBox(width: 6),
                  AnimatedDefaultTextStyle(
                    duration: const Duration(milliseconds: 300),
                    curve: _ease,
                    style: base.copyWith(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: on || _hover ? p.text : p.textMuted,
                    ),
                    child: Text(widget.label),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '${widget.count}',
                    style: base.copyWith(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: p.textMuted,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
