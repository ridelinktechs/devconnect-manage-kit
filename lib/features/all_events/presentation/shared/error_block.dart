import 'package:flutter/material.dart';

import '../../../../components/text/text_component.dart';
import '../../../../core/theme/chrome_palette.dart';
import '../../../../core/theme/color_tokens.dart';

/// Tinted red code block used for stack traces and error payloads. Same
/// shape as [CodeBlock] but with an [ColorTokens.error] tint so the failure
/// is obvious in a glance.
class ErrorBlock extends StatelessWidget {
  final String text;
  final bool isDark;

  const ErrorBlock({super.key, required this.text, required this.isDark});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: ColorTokens.error.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(8),
        border:
            Border.all(color: ColorTokens.error.withValues(alpha: 0.15)),
      ),
      child: TextComponent(
        text,
        style: chromeMono(
          context,
          size: 11,
          color: ColorTokens.error.withValues(alpha: 0.9),
          weight: FontWeight.w400,
        ).copyWith(height: 1.5),
      ),
    );
  }
}
