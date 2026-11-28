import 'package:flutter/material.dart';
import '../../../../components/text/text_component.dart';
import '../../../../core/theme/chrome_palette.dart';
import '../../../../core/theme/color_tokens.dart';
import '../../../../core/utils/format/duration_format.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../../models/log/benchmark_entry.dart';

class BenchmarkWaterfall extends StatelessWidget {
  final BenchmarkEntry entry;
  final bool isDark;

  const BenchmarkWaterfall({
    super.key,
    required this.entry,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final totalDuration = entry.duration ?? 1;
    if (totalDuration == 0 || entry.steps.isEmpty) {
      return const SizedBox.shrink();
    }

    // Build segments: start -> step1 -> step2 -> ... -> end
    final segments = <_Segment>[];
    int prevTime = entry.startTime;

    for (int i = 0; i < entry.steps.length; i++) {
      final step = entry.steps[i];
      final delta = step.delta ?? (step.timestamp - prevTime);
      segments.add(
        _Segment(
          label: step.title,
          duration: delta,
          fraction: delta / totalDuration,
        ),
      );
      prevTime = step.timestamp;
    }

    // Final segment (last step -> end)
    if (entry.endTime != null) {
      final remaining = entry.endTime! - prevTime;
      if (remaining > 0) {
        segments.add(
          _Segment(
            label: S.of(context).benchFinish,
            duration: remaining,
            fraction: remaining / totalDuration,
          ),
        );
      }
    }

    final colors = [
      ColorTokens.chartBlue,
      ColorTokens.chartGreen,
      ColorTokens.chartAmber,
      ColorTokens.chartRed,
      const Color(0xFF8B5CF6),
      const Color(0xFFEC4899),
      const Color(0xFF06B6D4),
      const Color(0xFFFF6B35),
    ];

    return Container(
      height: 28,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        color: isDark
            ? Colors.white.withValues(alpha: 0.04)
            : Colors.black.withValues(alpha: 0.04),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: segments.asMap().entries.map((e) {
          final seg = e.value;
          final color = colors[e.key % colors.length];
          return Expanded(
            flex: (seg.fraction * 1000).round().clamp(1, 1000),
            child: Tooltip(
              message: '${seg.label}: ${formatDuration(seg.duration)}',
              child: Container(
                color: color.withValues(alpha: 0.7),
                alignment: Alignment.center,
                child: seg.fraction > 0.08
                    ? TextComponent(
                        formatDuration(seg.duration),
                        style: chromeMono(
                          context,
                          size: 9,
                          color: Colors.white,
                          weight: FontWeight.w600,
                        ),
                        overflow: TextOverflow.clip,
                        maxLines: 1,
                      )
                    : null,
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

class _Segment {
  final String label;
  final int duration;
  final double fraction;

  const _Segment({
    required this.label,
    required this.duration,
    required this.fraction,
  });
}
