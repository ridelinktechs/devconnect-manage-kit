import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/chrome_palette.dart';
import '../../../../core/theme/color_tokens.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../mock_server/presentation/shared/mock_look.dart';
import '../../../settings/presentation/shared/focus_ring.dart';
import '../../provider/network_control.dart';
import 'icon_btn.dart';

/// Picks the conditions applied to the apps' own requests, each with its
/// glyph and delay, or a delay of one's own. While requests are slowed or
/// cut off, the button says which in amber or red: a throttle left on is
/// easy to forget.
class ConditionsMenu extends ConsumerWidget {
  const ConditionsMenu({super.key});

  static IconData _icon(NetworkPreset preset) => switch (preset) {
    NetworkPreset.normal => LucideIcons.gauge,
    NetworkPreset.slow => LucideIcons.turtle,
    NetworkPreset.slow3g => LucideIcons.signalMedium,
    NetworkPreset.verySlow => LucideIcons.snail,
    NetworkPreset.stalled => LucideIcons.hourglass,
    NetworkPreset.custom => LucideIcons.slidersHorizontal,
    NetworkPreset.offline => LucideIcons.wifiOff,
  };

  /// [label] split into its name and the delay in parentheses after it, as
  /// `Slow (+500 ms)` splits into `Slow` and `+500 ms`.
  static (String, String?) _parts(String label) {
    final m = RegExp(r'^(.*?)\s*\((.+)\)$').firstMatch(label);
    return m == null ? (label, null) : (m.group(1)!, m.group(2));
  }

  Future<void> _askCustom(BuildContext context, WidgetRef ref) async {
    final ms = await showDialog<int>(
      context: context,
      builder: (_) =>
          _LatencyDialog(initial: ref.read(networkCustomLatencyProvider)),
    );
    if (ms != null) ref.read(networkPresetProvider.notifier).setCustom(ms);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ChromePalette.of(context);
    final loc = S.of(context);
    final current = ref.watch(networkPresetProvider);
    final customMs = ref.watch(networkCustomLatencyProvider);
    final accent = mockAccent(p.isDark);
    final text = (Theme.of(context).textTheme.bodyMedium ?? const TextStyle())
        .copyWith(fontSize: 13, height: 1.0);
    String label(NetworkPreset preset) =>
        networkPresetLabel(loc, preset, customMs: customMs);
    final tooltip = '${loc.networkConditions}: ${label(current)}';

    Widget item(NetworkPreset preset) {
      final (name, hint) = _parts(label(preset));
      final custom = preset == NetworkPreset.custom;
      return MenuItemButton(
        style: MenuItemButton.styleFrom(
          textStyle: text.copyWith(fontWeight: FontWeight.w500),
          foregroundColor: p.text,
          minimumSize: const Size(232, 34),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
        ),
        leadingIcon: Icon(
          _icon(preset),
          size: 15,
          color: preset == current ? accent : p.textMuted,
        ),
        trailingIcon: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (hint != null)
              Text(
                hint,
                style: text.copyWith(
                  fontSize: 12,
                  color: p.textMuted,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            const SizedBox(width: 10),
            SizedBox(
              width: 14,
              child: preset == current
                  ? Icon(LucideIcons.check, size: 14, color: accent)
                  : null,
            ),
          ],
        ),
        onPressed: () => custom
            ? _askCustom(context, ref)
            : ref.read(networkPresetProvider.notifier).set(preset),
        child: Text(custom ? '$name…' : name),
      );
    }

    return MenuAnchor(
      alignmentOffset: const Offset(0, 6),
      style: MenuStyle(
        padding: const WidgetStatePropertyAll(EdgeInsets.all(4)),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(color: p.border),
          ),
        ),
      ),
      menuChildren: [
        for (final preset in NetworkPreset.values) ...[
          if (preset == NetworkPreset.custom)
            Divider(height: 9, thickness: 1, color: p.border),
          item(preset),
        ],
      ],
      builder: (context, controller, _) {
        void toggle() =>
            controller.isOpen ? controller.close() : controller.open();
        if (current == NetworkPreset.normal) {
          return IconBtn(
            icon: LucideIcons.gauge,
            tooltip: tooltip,
            onTap: toggle,
          );
        }
        final (name, _) = _parts(label(current));
        return _ThrottlePill(
          icon: _icon(current),
          label: current == NetworkPreset.custom
              ? '+${formatLatency(customMs)}'
              : name,
          color: current == NetworkPreset.offline
              ? mockDanger(p.isDark)
              : (p.isDark ? ColorTokens.warning : const Color(0xFF9A6700)),
          tooltip: tooltip,
          onTap: toggle,
        );
      },
    );
  }
}

/// The conditions button while requests are slowed or cut off: the
/// condition's glyph and name on a wash of [color].
class _ThrottlePill extends StatefulWidget {
  final IconData icon;
  final String label;
  final Color color;
  final String tooltip;
  final VoidCallback onTap;

  const _ThrottlePill({
    required this.icon,
    required this.label,
    required this.color,
    required this.tooltip,
    required this.onTap,
  });

  @override
  State<_ThrottlePill> createState() => _ThrottlePillState();
}

class _ThrottlePillState extends State<_ThrottlePill> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final p = ChromePalette.of(context);
    return Tooltip(
      message: widget.tooltip,
      child: FocusRing(
        onTap: widget.onTap,
        radius: 8,
        selected: true,
        label: widget.tooltip,
        onHover: (v) => setState(() => _hover = v),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: 9),
          decoration: BoxDecoration(
            color: widget.color.withValues(
              alpha: (p.isDark ? 0.14 : 0.1) + (_hover ? 0.06 : 0),
            ),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: widget.color.withValues(alpha: 0.35)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(widget.icon, size: 14, color: widget.color),
              const SizedBox(width: 6),
              Text(
                widget.label,
                style: DefaultTextStyle.of(context).style.copyWith(
                  fontSize: 12,
                  height: 1.0,
                  fontWeight: FontWeight.w600,
                  color: widget.color,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Asks for the custom delay in milliseconds, [initial] filled in and
/// selected; pops it once it is a whole number up to [maxCustomLatencyMs].
/// Owns the field's controller, so it is disposed only once the dialog has
/// closed: its exit transition still builds the field.
class _LatencyDialog extends StatefulWidget {
  final int initial;

  const _LatencyDialog({required this.initial});

  @override
  State<_LatencyDialog> createState() => _LatencyDialogState();
}

class _LatencyDialogState extends State<_LatencyDialog> {
  late final _field = TextEditingController(text: '${widget.initial}')
    ..selection = TextSelection(
      baseOffset: 0,
      extentOffset: '${widget.initial}'.length,
    );

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  int? get _ms {
    final ms = int.tryParse(_field.text);
    return ms == null || ms > maxCustomLatencyMs ? null : ms;
  }

  void _apply() {
    final ms = _ms;
    if (ms != null) Navigator.pop(context, ms);
  }

  @override
  Widget build(BuildContext context) {
    final loc = S.of(context);
    final tooLong = _field.text.isNotEmpty && _ms == null;
    return AlertDialog(
      title: Text(loc.networkCustomLatencyTitle),
      content: SizedBox(
        width: 360,
        child: TextField(
          controller: _field,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(6),
          ],
          style: chromeMono(
            context,
            size: 14,
            color: Theme.of(context).colorScheme.onSurface,
          ),
          decoration: InputDecoration(
            suffixText: 'ms',
            helperText: tooLong ? null : loc.networkCustomLatencyHint,
            errorText: tooLong ? loc.networkCustomLatencyHint : null,
            helperMaxLines: 2,
            errorMaxLines: 2,
          ),
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _apply(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(loc.cancel),
        ),
        FilledButton(
          onPressed: _ms == null ? null : _apply,
          child: Text(loc.networkCustomLatencyApply),
        ),
      ],
    );
  }
}
