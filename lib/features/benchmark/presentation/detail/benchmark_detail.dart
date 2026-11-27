import 'dart:io';
import 'dart:ui' as ui;
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../components/text/text_component.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/color_tokens.dart';
import '../../../../core/utils/format/duration_format.dart';
import '../../../../core/utils/scroll/smooth_scroll_controller.dart';
import '../../../../core/utils/ui/toast_utils.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../../models/log/benchmark_entry.dart';
import 'benchmark_duration_color.dart';
import 'benchmark_info_card.dart';
import 'benchmark_step_row.dart';
import 'benchmark_waterfall.dart';

/// A benchmark's detail: timing, the steps as a waterfall and a list,
/// and a screenshot of it all.
class BenchmarkDetail extends StatefulWidget {
  final BenchmarkEntry entry;
  final bool isDark;
  final VoidCallback onClose;

  const BenchmarkDetail({
    super.key,
    required this.entry,
    required this.isDark,
    required this.onClose,
  });

  @override
  State<BenchmarkDetail> createState() => _BenchmarkDetailState();
}

class _BenchmarkDetailState extends State<BenchmarkDetail> {
  final _contentKey = GlobalKey();
  final _detailScrollController = SmoothScrollController();

  @override
  void dispose() {
    _detailScrollController.dispose();
    super.dispose();
  }

  Future<void> _takeScreenshot() async {
    try {
      final boundary =
          _contentKey.currentContext?.findRenderObject()
              as RenderRepaintBoundary?;
      if (boundary == null) return;

      final image = await boundary.toImage(pixelRatio: 2.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) return;

      final pngBytes = byteData.buffer.asUint8List();
      final fileName =
          'devconnect_benchmark_${DateTime.now().millisecondsSinceEpoch}.png';
      final location = await getSaveLocation(
        suggestedName: fileName,
        acceptedTypeGroups: [
          const XTypeGroup(label: 'PNG Image', extensions: ['png']),
        ],
      );
      if (location == null) return;

      final file = File(location.path);
      await file.writeAsBytes(pngBytes);
      if (mounted) showScreenshotSavedToast(context, filePath: file.path);
    } catch (e) {
      if (mounted) {
        showCopiedToast(context, label: S.of(context).screenshotFailed);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final isDark = widget.isDark;
    final startTime = DateFormat(
      'yyyy-MM-dd HH:mm:ss.SSS',
    ).format(DateTime.fromMillisecondsSinceEpoch(entry.startTime));
    final endTime = entry.endTime != null
        ? DateFormat(
            'yyyy-MM-dd HH:mm:ss.SSS',
          ).format(DateTime.fromMillisecondsSinceEpoch(entry.endTime!))
        : null;

    return Container(
      color: isDark ? ColorTokens.darkSurface : ColorTokens.lightSurface,
      child: Column(
        children: [
          // Header
          Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: isDark ? ColorTokens.darkBackground : Colors.white,
            ),
            child: Row(
              children: [
                Icon(LucideIcons.timer, size: 14, color: ColorTokens.secondary),
                const SizedBox(width: 8),
                TextComponent(
                  entry.title,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: ColorTokens.secondary,
                  ),
                ),
                const Spacer(),
                if (entry.duration != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: benchmarkDurationColor(
                        entry.duration!.toDouble(),
                      ).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: TextComponent(
                      formatDuration(entry.duration!),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        fontFamily: AppConstants.monoFontFamily,
                        color: benchmarkDurationColor(
                          entry.duration!.toDouble(),
                        ),
                      ),
                    ),
                  ),
                const SizedBox(width: 8),
                Tooltip(
                  message: S.of(context).captureAsImage,
                  child: IconButton(
                    icon: Icon(
                      LucideIcons.camera,
                      size: 14,
                      color: isDark ? Colors.grey[500] : Colors.grey[600],
                    ),
                    onPressed: _takeScreenshot,
                    splashRadius: 14,
                    constraints: const BoxConstraints(
                      minWidth: 28,
                      minHeight: 28,
                    ),
                    padding: EdgeInsets.zero,
                  ),
                ),
                const SizedBox(width: 2),
                IconButton(
                  icon: Icon(
                    LucideIcons.x,
                    size: 14,
                    color: isDark ? Colors.grey[500] : Colors.grey[600],
                  ),
                  onPressed: widget.onClose,
                  tooltip: 'Close',
                  splashRadius: 14,
                  constraints: const BoxConstraints(
                    minWidth: 28,
                    minHeight: 28,
                  ),
                  padding: EdgeInsets.zero,
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          // Info
          Expanded(
            child: RepaintBoundary(
              key: _contentKey,
              child: SingleChildScrollView(
                controller: _detailScrollController,
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Timing info
                    BenchmarkInfoCard(
                      isDark: isDark,
                      children: [
                        BenchmarkInfoRow(
                          label: S.of(context).start,
                          value: startTime,
                        ),
                        if (endTime != null)
                          BenchmarkInfoRow(
                            label: S.of(context).end,
                            value: endTime,
                          ),
                        if (entry.duration != null)
                          BenchmarkInfoRow(
                            label: S.of(context).duration,
                            value: formatDuration(entry.duration!),
                            valueColor: benchmarkDurationColor(
                              entry.duration!.toDouble(),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    // Steps timeline
                    if (entry.steps.isNotEmpty) ...[
                      TextComponent(
                        'Steps (${entry.steps.length})',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: isDark
                              ? ColorTokens.lightBackground
                              : Colors.black87,
                        ),
                      ),
                      const SizedBox(height: 10),
                      // Waterfall chart
                      BenchmarkWaterfall(entry: entry, isDark: isDark),
                      const SizedBox(height: 12),
                      // Step list
                      ...entry.steps.asMap().entries.map(
                        (e) => BenchmarkStepRow(
                          index: e.key,
                          step: e.value,
                          totalDuration: entry.duration ?? 1,
                          isDark: isDark,
                        ),
                      ),
                    ] else
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: TextComponent(
                          S.of(context).noIntermediateSteps,
                          style: TextStyle(
                            fontSize: 12,
                            color: ColorTokens.mutedText(context),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
