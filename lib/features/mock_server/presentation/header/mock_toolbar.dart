import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/chrome_palette.dart';
import '../../../../core/theme/color_tokens.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../../server/providers/server_providers.dart';
import '../../../../server/ws_message_handler.dart';
import '../../../../components/feedback/command_feedback.dart';
import '../../../round/provider/round_providers.dart';
import '../../../settings/presentation/shared/action_button.dart';
import '../../../settings/presentation/shared/status_chip.dart';
import '../../../settings/presentation/tips/page_guide_button.dart';
import '../shared/mock_look.dart';

/// The Mock Server's title bar: how many rules there are, which device they
/// go to and whether it is kept in step, and the page's actions.
class MockToolbar extends ConsumerWidget {
  final VoidCallback onAdd;
  final VoidCallback onPush;
  final VoidCallback onClear;
  final VoidCallback onImport;
  final VoidCallback onExport;

  const MockToolbar({
    super.key,
    required this.onAdd,
    required this.onPush,
    required this.onClear,
    required this.onImport,
    required this.onExport,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final loc = S.of(context);
    final p = ChromePalette.of(context);
    final rules = ref.watch(mockRulesProvider);
    final target = ref.watch(roundActionTargetProvider);
    final allDevices = ref.watch(selectedDeviceProvider) == allDevicesValue;
    final device = target == null
        ? null
        : ref
              .watch(connectedDevicesProvider)
              .where((d) => d.deviceId == target)
              .firstOrNull;
    final sync = ref.watch(mockRulesSyncProvider);
    final synced = target != null && sync.containsKey(target);
    final answer = synced ? sync[target] : null;
    final full = device?.deviceName ?? target ?? '';
    final name = full.length > 16 ? '${full.substring(0, 15)}…' : full;
    final amber = p.isDark ? ColorTokens.warning : const Color(0xFF9A6700);

    final (chip, tip) = switch ((target, synced, answer?.status)) {
      (null, _, _) => (
        StatusChip(
          color: p.textMuted,
          icon: LucideIcons.smartphone,
          label: allDevices ? loc.mockAllDevicesPickOne : loc.mockNoDeviceSelected,
        ),
        loc.mockPickDeviceTip,
      ),
      (_, false, _) => (
        StatusChip(color: amber, label: '$name · ${loc.mockSyncNotPushed}'),
        loc.mockNotPushedTip,
      ),
      (_, true, null) => (
        StatusChip(color: p.textMuted, label: '$name · ${loc.breakpointSyncSending}'),
        loc.mockSendingTip,
      ),
      (_, true, CommandStatus.rejected) => (
        StatusChip(
          color: mockDanger(p.isDark),
          label: '$name · ${commandStatusLabel(loc, answer)}',
        ),
        rejectionText(loc, answer!.reason),
      ),
      (_, true, CommandStatus.timedOut) => (
        StatusChip(color: amber, label: '$name · ${loc.breakpointSyncNoAnswer}'),
        loc.mockNoAnswerTip,
      ),
      (_, true, _) => (
        StatusChip(color: p.success, pulse: true, label: '$name · ${loc.breakpointSyncLive}'),
        loc.mockLiveTip,
      ),
    };
    final live =
        answer?.status == CommandStatus.acked ||
        answer?.status == CommandStatus.result;

    return Container(
      height: 52,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      color: p.isDark ? ColorTokens.darkBackground : Colors.white,
      child: Row(
        children: [
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        LucideIcons.server,
                        size: 16,
                        color: ColorTokens.primary,
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          loc.tipMockTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                      const PageGuideButton(route: '/mock-server'),
                    ],
                  ),
                ),
                Flexible(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 12),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Tooltip(
                        message: full.isEmpty ? tip : '$full\n$tip',
                        child: chip,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          ActionButton(
            label: loc.mockClearDevice,
            icon: LucideIcons.eraser,
            color: mockDanger(p.isDark),
            onTap: target == null ? null : onClear,
          ),
          const SizedBox(width: 8),
          ActionButton(
            label: loc.mockPushAll,
            icon: LucideIcons.send,
            color: live ? mockAccent(p.isDark) : ColorTokens.primary,
            filled: !live,
            onTap: target == null || rules.isEmpty ? null : onPush,
          ),
          const SizedBox(width: 8),
          ActionButton(
            label: loc.breakpointAddRule,
            icon: LucideIcons.plus,
            color: rules.isEmpty ? ColorTokens.primary : mockAccent(p.isDark),
            filled: rules.isEmpty,
            onTap: onAdd,
          ),
          const SizedBox(width: 4),
          MenuAnchor(
            menuChildren: [
              MenuItemButton(
                leadingIcon: const Icon(LucideIcons.fileUp, size: 14),
                onPressed: onImport,
                child: Text(loc.mockImportRules),
              ),
              MenuItemButton(
                leadingIcon: const Icon(LucideIcons.fileDown, size: 14),
                onPressed: rules.isEmpty ? null : onExport,
                child: Text(loc.mockExportRules),
              ),
            ],
            builder: (context, menu, _) => IconButton(
              tooltip: loc.mockImportExportTip,
              icon: Icon(LucideIcons.ellipsisVertical, size: 16, color: p.textMuted),
              onPressed: () => menu.isOpen ? menu.close() : menu.open(),
            ),
          ),
        ],
      ),
    );
  }
}
