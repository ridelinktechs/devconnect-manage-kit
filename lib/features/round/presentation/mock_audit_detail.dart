import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/theme/chrome_palette.dart';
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
      ('Method', entry.method, true),
      ('URL', entry.url.isEmpty ? '—' : entry.url, true),
      (
        'Rule',
        entry.matchedRuleName.isNotEmpty
            ? entry.matchedRuleName
            : entry.matchedRuleId.isEmpty
            ? '—'
            : entry.matchedRuleId,
        false,
      ),
      ('Matched pattern', entry.matchedPattern ?? 'not known', true),
      (
        'Status',
        '${entry.statusCode} ${statusReason(entry.statusCode)}'.trim(),
        true,
      ),
      (
        'Delay',
        delay == null
            ? 'not known'
            : (delay <= 0 ? 'none' : formatDelay(delay)),
        false,
      ),
      ('Time', DateFormat('yyyy-MM-dd HH:mm:ss.SSS').format(at), true),
      ('Device', device, false),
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
                  'Mocked request',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              IconButton(
                tooltip: 'Close',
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
