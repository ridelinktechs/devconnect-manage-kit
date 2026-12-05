import 'package:flutter/material.dart';

import '../../core/theme/chrome_palette.dart';

/// The app and device an event came from, after its platform's glyph in
/// the brand color: quiet, beside the event it names.
class DeviceSource extends StatelessWidget {
  /// The handshake's `platform`, e.g. `react_native`.
  final String platform;

  /// "App · device".
  final String source;
  final double size;

  const DeviceSource({
    super.key,
    required this.platform,
    required this.source,
    this.size = 12,
  });

  @override
  Widget build(BuildContext context) {
    final p = ChromePalette.of(context);
    final (icon, brand) = platformLook(platform, isDark: p.isDark);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: size, color: brand),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            source,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
            style: DefaultTextStyle.of(
              context,
            ).style.copyWith(fontSize: size, color: p.textMuted),
          ),
        ),
      ],
    );
  }
}
