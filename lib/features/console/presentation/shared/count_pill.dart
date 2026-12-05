import 'package:flutter/material.dart';

import '../../../../core/theme/chrome_palette.dart';

/// Neutral grey "count" pill used in the console toolbar (vs the
/// colored count pill in error_inspector). Local copy — color/alpha
/// palette differs from `error_inspector/shared/count_pill.dart`.
class CountPill extends StatelessWidget {
  final String text;

  const CountPill({super.key, required this.text});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.08)
            : Colors.black.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        text,
        style: chromeMono(
          context,
          size: 11,
          color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
          weight: FontWeight.w600,
        ),
      ),
    );
  }
}