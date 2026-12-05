import 'package:flutter/material.dart';

import '../../../../core/theme/chrome_palette.dart';
import '../../../../core/theme/color_tokens.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../../models/network/breakpoint.dart';
import 'hit_countdown.dart';

/// One paused request: where it stopped, what it is, on which device, and
/// how long until the app lets it go on by itself.
class BreakpointHitRow extends StatelessWidget {
  final BreakpointHit hit;
  final String deviceName;
  final bool selected;
  final VoidCallback onTap;

  const BreakpointHitRow({
    super.key,
    required this.hit,
    required this.deviceName,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = ChromePalette.of(context);
    final response = hit.stage == 'response';
    final tint = response ? ColorTokens.info : ColorTokens.warning;
    final small = TextStyle(fontSize: 11, color: p.textMuted);
    return InkWell(
      onTap: onTap,
      child: Container(
        color: selected ? p.selected : null,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: tint.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                response ? S.of(context).breakpointResponseTag : S.of(context).breakpointRequestTag,
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w800,
                  color: tint,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${hit.method} ${hit.url}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: chromeMono(context, size: 12, color: p.text),
                  ),
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          deviceName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: small,
                        ),
                      ),
                      Text(' · ', style: small),
                      Flexible(
                        child: HitCountdown(
                          receivedAt: hit.receivedAt,
                          style: small,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
