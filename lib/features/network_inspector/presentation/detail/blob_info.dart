import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/chrome_palette.dart';
import '../../../../core/theme/color_tokens.dart';
import '../../../../l10n/generated/app_localizations.dart';

/// Empty-state-ish widget shown in place of a body viewer when the SDK
/// captured a binary blob. Renders the placeholder's label + size in a
/// neutral "data was hidden" message, so users know the request succeeded
/// but the payload is not displayable as text.
class BlobInfo extends StatelessWidget {
  final String label;
  final int sizeBytes;
  final bool isDark;

  /// Where the body can be fetched again, for a button that opens it in
  /// the Mac's default app (a video in QuickTime, a PDF in Preview…).
  final String? openUrl;

  const BlobInfo({
    super.key,
    required this.label,
    required this.sizeBytes,
    required this.isDark,
    this.openUrl,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(LucideIcons.package,
                size: 28, color: isDark ? Colors.white38 : Colors.black38),
            const SizedBox(height: 12),
            Text(
              S.of(context).binaryBody(label),
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: isDark
                    ? ColorTokens.lightBackground
                    : ColorTokens.darkNeutral,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              S.of(context).binaryBodySize(
                AppConstants.formatBytes(sizeBytes),
                sizeBytes,
              ),
              style: chromeMono(
                context,
                size: 12,
                color: isDark ? Colors.white54 : Colors.black54,
                weight: FontWeight.w400,
              ),
            ),
            const SizedBox(height: 8),
            if (openUrl case final url?)
              OutlinedButton.icon(
                onPressed: () => launchUrl(Uri.parse(url)),
                icon: const Icon(LucideIcons.externalLink, size: 14),
                label: Text(S.of(context).openWithDefaultApp),
              )
            else
              Text(
                S.of(context).binaryBodyHint,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11,
                  color: ColorTokens.mutedText(context),
                ),
              ),
          ],
        ),
      ),
    );
  }
}