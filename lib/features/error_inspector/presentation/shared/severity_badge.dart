import 'package:flutter/material.dart';

import '../../../../l10n/generated/app_localizations.dart';
import '../../../../models/log/error_event.dart';
import 'error_tokens.dart' show errorSeverityLabel, severityColor;

/// Tinted uppercase pill that labels an [ErrorSeverity] (FATAL / CRASH /
/// ERROR / WARNING / INFO). Uses the severity's accent color at 20% for
/// the fill so the badge reads as a soft tag rather than a solid badge.
class SeverityBadge extends StatelessWidget {
  final ErrorSeverity severity;

  const SeverityBadge({super.key, required this.severity});

  @override
  Widget build(BuildContext context) {
    final color = severityColor(severity);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.2),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        errorSeverityLabel(S.of(context), severity).toUpperCase(),
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}