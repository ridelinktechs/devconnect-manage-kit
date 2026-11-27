import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'empty_state_with_pulse.dart';

/// What a page shows while it holds entries but no device is selected,
/// which happens only while none is connected.
class NoDeviceHint extends StatelessWidget {
  const NoDeviceHint({super.key});

  @override
  Widget build(BuildContext context) => const EmptyStateWithPulse(
    icon: LucideIcons.smartphone,
    title: 'No device selected',
    subtitle:
        'Entries show for the device picked in the bottom bar. Connect an '
        'app to pick one.',
  );
}
