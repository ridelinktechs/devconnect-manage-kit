// Lucian UX/UI Prompt #019 · MIT License (c) 2026 Seokwoooo · https://lucianlabs.dev/uxui-prompt/#019
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/chrome_palette.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../settings/presentation/shared/focus_ring.dart';
import '../shared/manager_look.dart';

/// A state library toggle in the State Inspector header, after the
/// multi-select chip of Lucian #019: it springs when pressed and eases
/// between on and off. On, it sits on a soft fill with the library's glyph
/// in its color, as the library's pill does in the timeline; off, it is
/// only outlined, with an eye-off glyph and quieter text. It always shows
/// how many changes of the library match, so turning one off never hides
/// changes silently.
class ManagerFilterChip extends StatefulWidget {
  final ManagerLook look;
  final int count;
  final bool isActive;
  final VoidCallback onTap;

  const ManagerFilterChip({
    super.key,
    required this.look,
    required this.count,
    required this.isActive,
    required this.onTap,
  });

  @override
  State<ManagerFilterChip> createState() => _ManagerFilterChipState();
}

class _ManagerFilterChipState extends State<ManagerFilterChip> {
  static const _ease = Cubic(0.2, 0.8, 0.2, 1);
  static const _spring = Cubic(0.34, 1.45, 0.64, 1);

  bool _hover = false;
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final p = ChromePalette.of(context);
    final on = widget.isActive;
    final look = widget.look;
    final base = DefaultTextStyle.of(context).style;
    final tray = p.isDark ? Colors.white : Colors.black;
    return Tooltip(
      message: on
          ? S.of(context).stateHideChanges(look.label)
          : S.of(context).stateShowChanges(look.label),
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
            label: '${look.label} ${widget.count}',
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
                      on ? look.icon : LucideIcons.eyeOff,
                      key: ValueKey(on),
                      size: 12.5,
                      color: on ? look.ink(p.isDark) : p.textMuted,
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
                    child: Text(look.label),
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
