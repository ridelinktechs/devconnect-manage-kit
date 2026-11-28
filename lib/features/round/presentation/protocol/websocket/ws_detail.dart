import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../core/theme/chrome_palette.dart';
import '../../../../../core/utils/ui/toast_utils.dart';
import '../../../../../l10n/generated/app_localizations.dart';
import '../../../../../models/round/protocol_entry.dart';
import '../shared/meta_chip.dart';
import 'icon_text_btn.dart';

class WsDetail extends StatelessWidget {
  final WebsocketFrameEntry entry;
  const WsDetail({super.key, required this.entry});

  @override
  Widget build(BuildContext context) {
    final loc = S.of(context);
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                entry.url.isEmpty ? loc.protocolNoUrl : entry.url,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              IconTextBtn(
                icon: LucideIcons.copy,
                label: loc.copy,
                onTap: () {
                  Clipboard.setData(ClipboardData(text: entry.payload));
                  showCopiedToast(context, label: loc.protocolFrameCopied);
                },
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              MetaChip(
                label: loc.protocolMetaDirection,
                value: _directionLabel(loc, entry.direction),
                color: const Color(0xFF00CEC9),
              ),
              const SizedBox(width: 6),
              MetaChip(
                label: loc.protocolMetaSize,
                value: '${entry.sizeBytes} B',
                color: const Color(0xFF74B9FF),
              ),
              if (entry.closeCode != null) ...[
                const SizedBox(width: 6),
                MetaChip(
                  label: loc.protocolMetaCode,
                  value: '${entry.closeCode}',
                  color: const Color(0xFFFDAA5E),
                ),
              ],
              const SizedBox(width: 6),
              MetaChip(
                label: loc.protocolMetaAt,
                value: DateFormat(
                  'HH:mm:ss.SSS',
                ).format(DateTime.fromMillisecondsSinceEpoch(entry.timestamp)),
                color: Colors.grey,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: theme.brightness == Brightness.dark
                    ? const Color(0xFF1E1E1E)
                    : const Color(0xFFFAFAFA),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: theme.dividerColor.withValues(alpha: 0.5),
                ),
              ),
              child: SingleChildScrollView(
                child: SelectableText(
                  // A close shows its reason; a frame, its payload.
                  _prettyOrRaw(
                    loc,
                    entry.payload.isEmpty
                        ? entry.closeReason ?? ''
                        : entry.payload,
                  ),
                  style: chromeMono(context, size: 12, color: ChromePalette.of(context).text, weight: FontWeight.w400),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// A frame's [direction] as a word in the UI's language; any other the
  /// SDK sends shows as is.
  static String _directionLabel(S loc, String direction) =>
      switch (direction) {
        'sent' => loc.protocolWsSent,
        'received' => loc.protocolWsReceived,
        'open' => loc.protocolWsOpen,
        'close' => loc.protocolWsClose,
        'error' => loc.protocolError,
        _ => direction,
      };

  String _prettyOrRaw(S loc, String raw) {
    if (raw.isEmpty) return loc.protocolEmpty;
    try {
      final decoded = jsonDecode(raw);
      return const JsonEncoder.withIndent('  ').convert(decoded);
    } catch (_) {
      return raw;
    }
  }
}
