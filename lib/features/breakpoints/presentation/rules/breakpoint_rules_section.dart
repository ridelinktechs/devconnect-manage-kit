import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/chrome_palette.dart';
import '../../../../core/theme/color_tokens.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../../models/device_info.dart';
import '../../../../server/providers/server_providers.dart';
import '../../../../server/ws_message_handler.dart';
import '../../../../components/feedback/command_feedback.dart';
import '../../../settings/presentation/shared/status_chip.dart';
import '../../provider/breakpoint_providers.dart';
import 'breakpoint_rule_row.dart';

/// The breakpoint rules, a way to add one, and whether each connected
/// device has them.
class BreakpointRulesSection extends ConsumerWidget {
  const BreakpointRulesSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ChromePalette.of(context);
    final rules = ref.watch(breakpointRulesProvider);
    final sync = ref.watch(breakpointSyncProvider);
    final devices = ref.watch(connectedDevicesProvider);
    final amber = p.isDark ? ColorTokens.warning : const Color(0xFF9A6700);

    (String, Color) pushState(DeviceInfo d) {
      if (!takesBreakpoints(d)) {
        return (
          d.trust == 'none' ? S.of(context).breakpointSyncNotPaired : S.of(context).breakpointSyncUnsupported,
          p.textMuted,
        );
      }
      if (!sync.containsKey(d.deviceId)) return (S.of(context).breakpointSyncNotSent, amber);
      final answer = sync[d.deviceId];
      return switch (answer?.status) {
        null => (S.of(context).breakpointSyncSending, p.textMuted),
        CommandStatus.rejected => (
          commandStatusLabel(S.of(context), answer)!,
          ColorTokens.error,
        ),
        CommandStatus.timedOut => (S.of(context).breakpointSyncNoAnswer, amber),
        _ => (S.of(context).breakpointSyncLive, p.success),
      };
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 8, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  S.of(context).breakpointRulesTitle,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              TextButton.icon(
                onPressed: () =>
                    ref.read(breakpointRulesProvider.notifier).add(),
                icon: const Icon(LucideIcons.plus, size: 14),
                label: Text(S.of(context).breakpointAddRule),
              ),
            ],
          ),
        ),
        if (devices.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final d in devices)
                  if (pushState(d) case (final label, final color))
                    StatusChip(color: color, label: '${d.deviceName} · $label'),
              ],
            ),
          ),
        if (rules.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
            child: Text(
              S.of(context).breakpointRulesEmpty,
              style: TextStyle(fontSize: 12, color: p.textMuted),
            ),
          )
        else
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 320),
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: rules.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (_, i) =>
                  BreakpointRuleRow(key: ValueKey(rules[i].id), rule: rules[i]),
            ),
          ),
      ],
    );
  }
}
