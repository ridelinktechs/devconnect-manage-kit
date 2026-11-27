import 'package:flutter/material.dart';
import '../../../../components/text/text_component.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/color_tokens.dart';

class BenchmarkInfoCard extends StatelessWidget {
  final bool isDark;
  final List<Widget> children;

  const BenchmarkInfoCard({
    super.key,
    required this.isDark,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? ColorTokens.darkBackground : Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.06)
              : Colors.black.withValues(alpha: 0.06),
        ),
      ),
      child: Column(children: children),
    );
  }
}

class BenchmarkInfoRow extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;

  const BenchmarkInfoRow({
    super.key,
    required this.label,
    required this.value,
    this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          SizedBox(
            width: 70,
            child: TextComponent(
              label,
              style: TextStyle(fontSize: 11, color: ColorTokens.mutedText(context)),
            ),
          ),
          Expanded(
            child: TextComponent(
              value,
              style: TextStyle(
                fontSize: 11,
                fontFamily: AppConstants.monoFontFamily,
                fontWeight: FontWeight.w500,
                color:
                    valueColor ??
                    (isDark ? ColorTokens.lightBackground : Colors.black87),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
