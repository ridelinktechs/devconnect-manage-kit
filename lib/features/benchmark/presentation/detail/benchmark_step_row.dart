import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../../components/text/text_component.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/color_tokens.dart';
import '../../../../core/utils/format/duration_format.dart';
import '../../../../models/log/benchmark_entry.dart';
import 'benchmark_duration_color.dart';

class BenchmarkStepRow extends StatelessWidget {
  final int index;
  final BenchmarkStep step;
  final int totalDuration;
  final bool isDark;

  const BenchmarkStepRow({
    super.key,
    required this.index,
    required this.step,
    required this.totalDuration,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final delta = step.delta ?? 0;
    final pct = totalDuration > 0
        ? (delta / totalDuration * 100).toStringAsFixed(1)
        : '0.0';
    final time = DateFormat(
      'HH:mm:ss.SSS',
    ).format(DateTime.fromMillisecondsSinceEpoch(step.timestamp));

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: isDark
                ? Colors.white.withValues(alpha: 0.04)
                : Colors.black.withValues(alpha: 0.04),
          ),
        ),
      ),
      child: Row(
        children: [
          // Step number
          Container(
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: ColorTokens.secondary.withValues(alpha: 0.12),
            ),
            alignment: Alignment.center,
            child: TextComponent(
              '${index + 1}',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: ColorTokens.secondary,
              ),
            ),
          ),
          const SizedBox(width: 10),
          // Title
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextComponent(
                  step.title,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: isDark
                        ? ColorTokens.lightBackground
                        : Colors.black87,
                  ),
                ),
                TextComponent(
                  time,
                  style: TextStyle(
                    fontSize: 10,
                    fontFamily: AppConstants.monoFontFamily,
                    color: ColorTokens.mutedText(context),
                  ),
                ),
              ],
            ),
          ),
          // Delta
          TextComponent(
            '+${formatDuration(delta)}',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              fontFamily: AppConstants.monoFontFamily,
              color: benchmarkDurationColor(delta.toDouble()),
            ),
          ),
          const SizedBox(width: 8),
          // Percentage
          SizedBox(
            width: 44,
            child: TextComponent(
              '$pct%',
              style: TextStyle(
                fontSize: 10,
                fontFamily: AppConstants.monoFontFamily,
                color: ColorTokens.mutedText(context),
              ),
              textAlign: TextAlign.right,
            ),
          ),
        ],
      ),
    );
  }
}
