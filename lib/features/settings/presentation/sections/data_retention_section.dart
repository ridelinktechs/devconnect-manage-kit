import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/providers/retention_provider.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../../core/theme/chrome_palette.dart';
import '../../../last_connected/provider/last_connected_providers.dart';
import '../controls/settings_row.dart';
import '../controls/stretch_switch.dart';
import '../header/section_title.dart';
import '../shared/preset_dropdown.dart';

/// Hard data-retention cap. When the per-feature list exceeds this
/// limit, the oldest entries are dropped FIFO. Async ops keep their
/// pending `start` rows in preference to resolved/rejected ones.
///
/// This is destructive — it actually mutates the underlying state, so
/// the related setting (`All Events Display Limit`) is view-only.
class DataRetentionSection extends ConsumerWidget {
  const DataRetentionSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preset = ref.watch(retentionLimitProvider);
    final clearOnReload = ref.watch(clearOnReloadProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(
          icon: LucideIcons.database,
          title: S.of(context).dataRetention,
        ),
        Text(
          S.of(context).dataRetentionDesc,
          style: TextStyle(
            fontSize: 12,
            height: 1.45,
            color: ChromePalette.of(context).textMuted,
          ),
        ),
        const SizedBox(height: 10),
        SettingsRow(
          first: true,
          title: S.of(context).maxItems,
          description: S.of(context).dataRetentionHelper,
          control: PresetDropdown(
            selected: preset,
            onSelected: (p) => ref.read(retentionLimitProvider.notifier).set(p),
          ),
        ),
        SettingsRow(
          title: 'Clear data when an app reloads',
          description: clearOnReload
              ? "A reloading app's data moves to History, and its pages "
                    'start empty.'
              : "A reloading app's data stays, with an \"App reloaded\" "
                    'line in Console and All Events where it happened.',
          control: Align(
            alignment: Alignment.centerRight,
            child: StretchSwitch(
              value: clearOnReload,
              label: 'Clear data when an app reloads',
              onChanged: (v) => ref.read(clearOnReloadProvider.notifier).set(v),
            ),
          ),
        ),
      ],
    );
  }
}