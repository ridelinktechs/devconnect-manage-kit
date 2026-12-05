import 'package:flutter/material.dart' hide FilterChip;

import '../../../../core/theme/color_tokens.dart';
import '../buttons/pressable_button.dart';

/// A single filter chip on the All Events filter bar (LOG / API / STATE /
/// …) with a per-type color and live count. Uses the shared
/// [PressableButton] for tactile feedback so it matches every other
/// tap-target on the page.
class FilterChip extends StatelessWidget {
  final String label;
  final int count;
  final IconData icon;
  final Color color;
  final bool isActive;
  final VoidCallback onTap;

  /// Whether the chip turns a mode on, as errors only does, rather than
  /// showing a kind: off it keeps its color, on it fills with it.
  final bool isMode;

  const FilterChip({
    super.key,
    required this.label,
    required this.count,
    required this.icon,
    required this.color,
    required this.isActive,
    required this.onTap,
    this.isMode = false,
  });

  @override
  Widget build(BuildContext context) {
    final lit = isActive || isMode;
    final filled = isMode && isActive;
    final ink = filled ? ColorTokens.darkBackground : color;
    return PressableButton(
      onTap: onTap,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: filled
                ? color
                : lit
                ? color.withValues(alpha: 0.1)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: filled
                  ? color
                  : lit
                  ? color.withValues(alpha: 0.3)
                  : Colors.grey.withValues(alpha: 0.1),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon,
                  size: 13,
                  color: lit ? ink : Colors.grey[600]),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: lit ? ink : Colors.grey[600],
                  letterSpacing: 0.3,
                ),
              ),
              const SizedBox(width: 5),
              Text(
                '$count',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  color: lit
                      ? ink.withValues(alpha: 0.7)
                      : ColorTokens.mutedText(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}