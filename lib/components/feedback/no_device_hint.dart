import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../l10n/generated/app_localizations.dart';
import 'empty_state_with_pulse.dart';

/// What a page shows while it holds entries but no device is selected,
/// which happens only while none is connected.
class NoDeviceHint extends StatelessWidget {
  const NoDeviceHint({super.key});

  @override
  Widget build(BuildContext context) => EmptyStateWithPulse(
    icon: LucideIcons.smartphone,
    title: S.of(context).mockNoDeviceSelected,
    subtitle:
        S.of(context).commonNoDeviceSubtitle,
  );
}
