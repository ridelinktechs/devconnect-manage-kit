import 'package:flutter/material.dart';

import '../../../../core/theme/chrome_palette.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../shared/mock_look.dart';

/// The top of the rule editor, over a hairline: the rule's name, the method
/// and URL pattern it matches, then how it answers in words. It follows the
/// draft as you type.
class RuleHeader extends StatelessWidget {
  final String name;
  final String method;
  final String url;

  /// Null while the status box doesn't hold a valid code.
  final int? status;
  final int? delayMs;
  final int devices;
  final String expires;
  final bool enabled;
  final Widget action;

  const RuleHeader({
    super.key,
    required this.name,
    required this.method,
    required this.url,
    required this.status,
    required this.delayMs,
    required this.devices,
    required this.expires,
    required this.enabled,
    required this.action,
  });

  @override
  Widget build(BuildContext context) {
    final p = ChromePalette.of(context);
    final loc = S.of(context);
    final base = DefaultTextStyle.of(context).style;
    final quiet = base.copyWith(
      fontSize: 12.5,
      height: 1.4,
      color: p.textMuted,
    );
    final code = status;
    // Splits "Answers {status}" around the code, whatever the word order.
    final answers = code == null
        ? null
        : loc.mockSummaryAnswers('\u0000').split('\u0000');
    final facts = [
      if (!enabled)
        Text(
          loc.mockSummaryPaused,
          style: quiet.copyWith(color: p.text, fontWeight: FontWeight.w600),
        ),
      if (answers != null && code != null)
        Text.rich(
          TextSpan(
            children: [
              TextSpan(text: answers.first),
              TextSpan(
                text: '$code ${statusReason(code)}'.trim(),
                style: chromeMono(
                  context,
                  size: 12.5,
                  color: statusInk(code, isDark: p.isDark),
                  weight: FontWeight.w700,
                ),
              ),
              TextSpan(text: answers.last),
            ],
          ),
          style: quiet,
        ),
      if (delayMs case final ms? when ms > 0)
        Text(loc.mockSummaryAfter(formatDelay(ms)), style: quiet),
      if (devices > 0) Text(loc.mockSummaryOnlyOn(devices), style: quiet),
      if (expires.isNotEmpty) Text(loc.mockSummaryUntil(expires), style: quiet),
    ];

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: p.border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name.trim().isEmpty ? loc.mockUnnamedRule : name.trim(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: base.copyWith(
                    fontSize: 17,
                    height: 1.25,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                    color: p.text,
                  ),
                ),
                const SizedBox(height: 5),
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '$method  ',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: methodInk(method, isDark: p.isDark),
                        ),
                      ),
                      TextSpan(text: url.trim().isEmpty ? '—' : url),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: chromeMono(context, size: 12.5, color: p.text),
                ),
                if (facts.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Wrap(spacing: 12, runSpacing: 2, children: facts),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          action,
        ],
      ),
    );
  }
}
