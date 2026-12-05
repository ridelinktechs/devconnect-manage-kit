import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/color_tokens.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../../models/performance/performance_entry.dart';
import '../badges/system_chip.dart';

/// The latest value of each custom metric the app reports, one chip per
/// label, under a "Custom" header styled like the System Status row.
class CustomMetricsRow extends StatelessWidget {
  final bool isDark;

  /// Latest sample by label (`customMetricsProvider`).
  final Map<String, PerformanceEntry> metrics;

  const CustomMetricsRow({
    super.key,
    required this.isDark,
    required this.metrics,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      color: isDark ? ColorTokens.darkSurface : Colors.white,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                LucideIcons.tag,
                size: 12,
                color: isDark ? Colors.white38 : Colors.black38,
              ),
              const SizedBox(width: 6),
              Text(
                S.of(context).custom,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: isDark ? Colors.white54 : ColorTokens.mutedTextLight,
                  letterSpacing: 0.5,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final MapEntry(key: label, value: entry) in metrics.entries)
                Tooltip(
                  message:
                      '${label.isEmpty ? S.of(context).perfUnnamedMetric : label}: ${_format(entry.value)}',
                  child: ConstrainedBox(
                    // A long label ellipsizes instead of overflowing.
                    constraints: const BoxConstraints(maxWidth: 240),
                    child: SystemChip(
                      icon: LucideIcons.gauge,
                      label: label.isEmpty ? S.of(context).perfUnnamedMetric : label,
                      value: _format(entry.value),
                      color: ColorTokens.chartBlue,
                      isDark: isDark,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  static String _format(double v) => v.isFinite && v == v.roundToDouble()
      ? '${v.toInt()}'
      : v.toStringAsFixed(2);
}
