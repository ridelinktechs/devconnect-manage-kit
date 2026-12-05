import 'dart:convert';

import 'package:flutter/material.dart';

import '../../../../../core/theme/chrome_palette.dart';
import '../../../../../l10n/generated/app_localizations.dart';

class CodeBlock extends StatelessWidget {
  final String text;
  const CodeBlock({super.key, required this.text});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pretty = _tryPretty(S.of(context), text);
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: theme.brightness == Brightness.dark
            ? const Color(0xFF1E1E1E)
            : const Color(0xFFFAFAFA),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: theme.dividerColor.withValues(alpha: 0.5)),
      ),
      child: SingleChildScrollView(
        child: SelectableText(
          pretty,
          style: chromeMono(context, size: 12, color: ChromePalette.of(context).text, weight: FontWeight.w400),
        ),
      ),
    );
  }

  String _tryPretty(S loc, String raw) {
    if (raw.isEmpty) return loc.protocolEmpty;
    try {
      final decoded = jsonDecode(raw);
      return const JsonEncoder.withIndent('  ').convert(decoded);
    } catch (_) {
      return raw;
    }
  }
}
