import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/theme/chrome_palette.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../../models/round/mock_entry.dart';
import '../../../server/providers/server_providers.dart';
import '../../mock_server/presentation/shared/mock_look.dart';

/// Everything known about one request a mock rule answered.
class MockAuditDetail extends ConsumerWidget {
  final MockedRequestEntry entry;
  final VoidCallback onClose;

  const MockAuditDetail({
    super.key,
    required this.entry,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loc = S.of(context);
    final p = ChromePalette.of(context);
    final device =
        ref
            .watch(connectedDevicesProvider)
            .where((d) => d.deviceId == entry.deviceId)
            .firstOrNull
            ?.deviceName ??
        entry.deviceId;
    final at = DateTime.fromMillisecondsSinceEpoch(entry.timestamp);
    final delay = entry.delayMs;
    final rows = [
      (loc.eventsMethod, entry.method, true),
      ('URL', entry.url.isEmpty ? '—' : entry.url, true),
      (
        loc.protocolAuditRule,
        entry.matchedRuleName.isNotEmpty
            ? entry.matchedRuleName
            : entry.matchedRuleId.isEmpty
            ? '—'
            : entry.matchedRuleId,
        false,
      ),
      (
        loc.protocolAuditMatchedPattern,
        entry.matchedPattern ?? loc.protocolAuditNotKnown,
        true,
      ),
      (
        loc.asyncMetaStatus,
        '${entry.statusCode} ${statusReason(entry.statusCode)}'.trim(),
        true,
      ),
      (
        loc.protocolAuditDelay,
        delay == null
            ? loc.protocolAuditNotKnown
            : (delay <= 0 ? loc.protocolAuditNone : formatDelay(delay)),
        false,
      ),
      (
        loc.protocolAuditTime,
        DateFormat('yyyy-MM-dd HH:mm:ss.SSS').format(at),
        true,
      ),
      (loc.eventsDevice, device, false),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 6, 6),
          child: Row(
            children: [
              Icon(LucideIcons.scrollText, size: 15, color: p.textMuted),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  loc.protocolAuditMockedRequest,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              IconButton(
                tooltip: loc.close,
                icon: const Icon(LucideIcons.x, size: 15),
                onPressed: onClose,
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              for (final (label, value, mono) in rows)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: p.textMuted,
                        ),
                      ),
                      const SizedBox(height: 3),
                      SelectableText(
                        value,
                        style: mono
                            ? chromeMono(context, size: 12.5, color: p.text)
                            : TextStyle(fontSize: 13, color: p.text),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
