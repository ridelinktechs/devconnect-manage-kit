import 'package:flutter/material.dart';

import '../../../../components/inputs/toggle_chip.dart';
import '../../../../core/theme/chrome_palette.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../shared/manager_look.dart';

/// A state library toggle in the State Inspector header: a [ToggleChip]
/// with the library's glyph in its color, as its pill shows in the
/// timeline, and how many changes of the library match.
class ManagerFilterChip extends StatelessWidget {
  final ManagerLook look;
  final int count;
  final bool isActive;
  final VoidCallback onTap;

  const ManagerFilterChip({
    super.key,
    required this.look,
    required this.count,
    required this.isActive,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final loc = S.of(context);
    return ToggleChip(
      icon: look.icon,
      color: look.ink(ChromePalette.of(context).isDark),
      label: look.label,
      count: count,
      isActive: isActive,
      tooltip: isActive
          ? loc.stateHideChanges(look.label)
          : loc.stateShowChanges(look.label),
      onTap: onTap,
    );
  }
}
