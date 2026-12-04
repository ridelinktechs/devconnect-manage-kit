import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../components/layout/edge_fade_scroll.dart';
import '../../../../core/theme/chrome_palette.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../../models/log/error_event.dart';
import '../../../settings/presentation/shared/focus_ring.dart';
import '../../provider/error_providers.dart';
import '../shared/count_up.dart';
import '../shared/error_tokens.dart';

/// The summary strip under the toolbar: how many errors the list shows,
/// then how many of each severity behind its glyph. A severity is a toggle,
/// as the platform chips are: tapped, its errors hide and its glyph turns to
/// an eye-off, its count still showing.
class InfoBar extends ConsumerWidget {
  const InfoBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ChromePalette.of(context);
    final total = ref.watch(errorCountProvider);
    final counts = ref.watch(errorSeverityCountsProvider);
    final shown = ref.watch(errorSeverityFilterProvider);
    return EdgeFadeScroll(
      child: Row(
        children: [
          Icon(LucideIcons.activity, size: 13, color: p.textMuted),
          const SizedBox(width: 6),
          Text(
            S.of(context).total,
            style: DefaultTextStyle.of(
              context,
            ).style.copyWith(fontSize: 12, color: p.textMuted),
          ),
          const SizedBox(width: 8),
          CountUp(
            value: total,
            style: chromeMono(
              context,
              size: 13,
              color: total > 0 ? p.text : p.textMuted,
              weight: FontWeight.w700,
            ),
          ),
          Container(
            width: 1,
            height: 16,
            margin: const EdgeInsets.symmetric(horizontal: 14),
            color: p.border,
          ),
          for (final severity in ErrorSeverity.values) ...[
            _SeverityToggle(
              severity: severity,
              count: counts[severity] ?? 0,
              shown: shown.contains(severity),
              onTap: () => ref
                  .read(errorSeverityFilterProvider.notifier)
                  .toggle(severity),
            ),
            const SizedBox(width: 4),
          ],
        ],
      ),
    );
  }
}

/// One severity in the strip: its glyph in its color while it has errors,
/// its name and count; outlined with an eye-off while hidden.
class _SeverityToggle extends StatefulWidget {
  final ErrorSeverity severity;
  final int count;
  final bool shown;
  final VoidCallback onTap;

  const _SeverityToggle({
    required this.severity,
    required this.count,
    required this.shown,
    required this.onTap,
  });

  @override
  State<_SeverityToggle> createState() => _SeverityToggleState();
}

class _SeverityToggleState extends State<_SeverityToggle> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final p = ChromePalette.of(context);
    final loc = S.of(context);
    final severity = widget.severity;
    final label = errorSeverityLabel(loc, severity);
    final on = widget.shown;
    final lit = on && widget.count > 0;
    final ink = severityInk(severity, isDark: p.isDark);
    final loud =
        severity == ErrorSeverity.fatal || severity == ErrorSeverity.crash;
    return Tooltip(
      message: on
          ? loc.errorsHidePlatform(label)
          : loc.errorsShowPlatform(label),
      child: FocusRing(
        onTap: widget.onTap,
        radius: 7,
        selected: on,
        label: '$label ${widget.count}',
        onHover: (v) => setState(() => _hover = v),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          height: 26,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: _hover ? p.hover : Colors.transparent,
            borderRadius: BorderRadius.circular(7),
            border: Border.all(color: on ? Colors.transparent : p.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                on ? severityIcon(severity) : LucideIcons.eyeOff,
                size: 13,
                color: lit ? ink : p.textMuted,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: DefaultTextStyle.of(context).style.copyWith(
                  fontSize: 12,
                  color: lit || _hover ? p.text : p.textMuted,
                ),
              ),
              const SizedBox(width: 6),
              CountUp(
                value: widget.count,
                style: chromeMono(
                  context,
                  size: 12.5,
                  color: lit ? (loud ? ink : p.text) : p.textMuted,
                  weight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
