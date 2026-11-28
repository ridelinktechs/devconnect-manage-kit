import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/providers/pairing_code_provider.dart';
import '../../core/theme/chrome_palette.dart';
import '../../core/theme/color_tokens.dart';
import '../../core/utils/ui/toast_utils.dart';
import '../../l10n/generated/app_localizations.dart';
import '../../server/providers/server_providers.dart';

/// Above the pages while the selected device is connected over Wi-Fi
/// without pairing: what that turns off, and the code that fixes it.
/// Dismissed per device until the app quits.
class UnpairedDeviceBanner extends ConsumerStatefulWidget {
  const UnpairedDeviceBanner({super.key});

  @override
  ConsumerState<UnpairedDeviceBanner> createState() =>
      _UnpairedDeviceBannerState();
}

class _UnpairedDeviceBannerState extends ConsumerState<UnpairedDeviceBanner> {
  final _dismissed = <String>{};

  @override
  Widget build(BuildContext context) {
    final selectedId = ref.watch(selectedDeviceProvider);
    final device = ref
        .watch(connectedDevicesProvider)
        .where((d) => d.deviceId == selectedId)
        .firstOrNull;
    if (device == null ||
        device.trust != 'none' ||
        _dismissed.contains(device.deviceId)) {
      return const SizedBox.shrink();
    }
    final code = ref.watch(pairingCodeProvider);
    final p = ChromePalette.of(context);

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
      decoration: BoxDecoration(
        color: ColorTokens.warning.withValues(alpha: p.isDark ? 0.12 : 0.16),
        border: Border(bottom: BorderSide(color: p.border)),
      ),
      child: Row(
        children: [
          const Icon(
            LucideIcons.shieldAlert,
            size: 16,
            color: ColorTokens.warning,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              S.of(context).shellUnpairedBanner(
                code,
                device.platform == 'ios' ? 'DevConnect.start' : 'DevConnect.init',
              ),
              style: TextStyle(fontSize: 12, height: 1.4, color: p.text),
            ),
          ),
          const SizedBox(width: 8),
          TextButton.icon(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: code));
              showCopiedToast(context, label: S.of(context).shellPairingCodeCopied);
            },
            icon: const Icon(LucideIcons.copy, size: 14),
            label: Text(S.of(context).shellCopyCode),
          ),
          IconButton(
            tooltip: S.of(context).commonDismiss,
            onPressed: () => setState(() => _dismissed.add(device.deviceId)),
            icon: Icon(LucideIcons.x, size: 14, color: p.textMuted),
          ),
        ],
      ),
    );
  }
}
