import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/providers/pairing_code_provider.dart';
import '../../../../core/theme/chrome_palette.dart';
import '../../../../l10n/generated/app_localizations.dart';

/// The code apps on other machines pair with, with Copy and Regenerate.
class PairingCodeRow extends ConsumerWidget {
  final void Function(String, [String?]) onCopy;

  const PairingCodeRow({super.key, required this.onCopy});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final code = ref.watch(pairingCodeProvider);
    final p = ChromePalette.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              'Pairing code',
              style: TextStyle(fontSize: 13, color: p.textMuted),
            ),
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: p.codeBg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: p.border),
              ),
              child: SelectableText(
                code,
                style: chromeMono(
                  context,
                  size: 13.5,
                  color: p.text,
                  weight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 4),
            Tooltip(
              message: S.of(context).copy,
              child: IconButton(
                onPressed: () => onCopy(code),
                icon: Icon(LucideIcons.copy, size: 15, color: p.textMuted),
                visualDensity: VisualDensity.compact,
              ),
            ),
            Tooltip(
              message: 'Regenerate (apps using the old code must be updated)',
              child: IconButton(
                onPressed: () =>
                    ref.read(pairingCodeProvider.notifier).regenerate(),
                icon: Icon(LucideIcons.refreshCw, size: 15, color: p.textMuted),
                visualDensity: VisualDensity.compact,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          'Only needed for physical devices over Wi-Fi: pass it as '
          'pairingCode to DevConnect.init. Simulators, emulators and USB '
          "don't need it.",
          style: TextStyle(fontSize: 12, color: p.textMuted),
        ),
      ],
    );
  }
}
