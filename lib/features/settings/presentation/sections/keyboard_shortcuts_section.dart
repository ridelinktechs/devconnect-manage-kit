import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/color_tokens.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../header/section_title.dart';
import '../tips/guide_steps.dart';

/// Settings → Guides: every keyboard shortcut, as keycaps (Ctrl for ⌘ off
/// macOS).
class KeyboardShortcutsSection extends StatelessWidget {
  const KeyboardShortcutsSection({super.key});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SectionTitle(icon: LucideIcons.keyboard, title: S.of(context).settingsKeyboardShortcuts),
      GuideSteps(steps: S.of(context).shortcutsSteps, color: ColorTokens.primary),
    ],
  );
}
