import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../components/text/text_component.dart';
import '../../../../core/theme/chrome_palette.dart';
import '../../../../core/theme/color_tokens.dart';
import '../../../../core/utils/scroll/smooth_scroll_controller.dart';
import '../../../../core/utils/ui/toast_utils.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../../models/log/error_event.dart';
import '../../../../server/providers/server_providers.dart';
import '../shared/copy_button.dart';
import '../shared/error_block.dart';
import 'platform_badge.dart';
import 'severity_badge.dart';

/// Right-pane detail for error events. Mirrors `ErrorDetailPanel` from
/// the error_inspector feature but in a single-scroll layout suitable
/// for the All Events side panel (no tabs). Local copy of the badge
/// widgets avoids a cross-feature import.
class ErrorDetail extends StatefulWidget {
  final ErrorEvent entry;

  const ErrorDetail({super.key, required this.entry});

  @override
  State<ErrorDetail> createState() => _ErrorDetailState();
}

class _ErrorDetailState extends State<ErrorDetail> {
  final _scrollController = SmoothScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _copyText(BuildContext context, String text, String label) {
    Clipboard.setData(ClipboardData(text: text));
    showCopiedToast(context, label: label);
  }

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return SingleChildScrollView(
      controller: _scrollController,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header row: severity + platform badges
          Row(
            children: [
              SeverityBadge(severity: entry.severity),
              const SizedBox(width: 6),
              PlatformBadge(platform: entry.platform),
            ],
          ),
          // Message
          const SizedBox(height: 16),
          Row(
            children: [
              Text(
                S.of(context).message,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: ColorTokens.mutedText(context),
                ),
              ),
              const Spacer(),
              CopyButton(
                tooltip: S.of(context).copyMessage,
                onTap: () => _copyText(
                  context,
                  entry.message,
                  S.of(context).eventsMessageCopied,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          TextComponent(
            entry.message,
            style: chromeMono(
              context,
              size: 12,
              color: isDark ? Colors.white : Colors.black87,
              weight: FontWeight.w400,
            ),
          ),
          // Stack trace
          if (entry.stackTrace != null) ...[
            const SizedBox(height: 16),
            Row(
              children: [
                Text(
                  S.of(context).stackTrace,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: ColorTokens.mutedText(context),
                  ),
                ),
                const Spacer(),
                CopyButton(
                  tooltip: S.of(context).eventsCopyStackTrace,
                  onTap: () => _copyText(
                    context,
                    entry.stackTrace!,
                    S.of(context).stackTraceCopied,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            ErrorBlock(text: entry.stackTrace!, isDark: isDark),
          ],
          // Details
          const SizedBox(height: 16),
          Text(
            S.of(context).details,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: ColorTokens.mutedText(context),
            ),
          ),
          const SizedBox(height: 6),
          _DetailRow(S.of(context).platform, entry.platform.name),
          _DetailRow(S.of(context).severity, entry.severity.name),
          _DetailRow(S.of(context).source, entry.source ?? S.of(context).eventsSourceUnknown),
          Consumer(
            builder: (context, ref, _) => !ref.watch(namesSourceProvider)
                ? const SizedBox.shrink()
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _DetailRow(S.of(context).deviceId, entry.deviceId),
                      if (entry.deviceInfo != null)
                        _DetailRow(S.of(context).deviceInfo, entry.deviceInfo!),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  final String label;
  final String value;

  const _DetailRow(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 80,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: ColorTokens.mutedText(context),
              ),
            ),
          ),
          Expanded(
            child: TextComponent(
              value,
              style: chromeMono(
                context,
                size: 11,
                color: Theme.of(context).brightness == Brightness.dark
                    ? Colors.white70
                    : Colors.black87,
                weight: FontWeight.w400,
              ),
            ),
          ),
        ],
      ),
    );
  }
}