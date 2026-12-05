// Lucian UX/UI Prompt #072 · MIT License (c) 2026 Seokwoooo · https://lucianlabs.dev/uxui-prompt/#072
// Lucian UX/UI Prompt #227 · MIT License (c) 2026 Seokwoooo · https://lucianlabs.dev/uxui-prompt/#227
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../components/inputs/focusable_tap.dart';
import '../../../../components/labels/device_source.dart';
import '../../../../core/preferences/stored_style.dart';
import '../../../../core/theme/chrome_palette.dart';
import '../../../../core/theme/color_tokens.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../../models/state/state_change.dart';
import '../../../../server/providers/server_providers.dart';
import '../../../console/presentation/event_row/log_message_spans.dart';
import '../../../mock_server/presentation/shared/mock_look.dart';
import '../../provider/state_providers.dart';
import '../shared/diff_summary.dart';
import '../shared/manager_look.dart';
import 'state_change_spans.dart';

final _time = DateFormat('HH:mm:ss.SSS');
const _tabular = [FontFeature.tabularFigures()];

/// Width of the library and platform column that leads a card.
const _column = 104.0;

/// Which layout the timeline's changes use: 0 cards led by a column of
/// library and platform, 1 cards led by the library's tile, 2 one-line rows.
final stateRowStyleProvider = NotifierProvider<StateRowStyle, int>(
  StateRowStyle.new,
);

/// The layout picked for the timeline; see [stateRowStyleProvider].
class StateRowStyle extends StoredStyle {
  @override
  String get key => 'stateRowStyle';

  @override
  int get count => 3;
}

/// How tall a change is in [style], the gap to the next one included.
double stateRowExtent(int style) => switch (style) {
  1 => 70,
  2 => 30,
  _ => 90,
};

/// One state change in the timeline, laid out as [stateRowStyleProvider]
/// says: the library in its color with its glyph, the store and action
/// colored like code, what the change added, changed and removed with the
/// values, then the app and device and the time, quieter. A change that
/// just arrived glows for a moment like the new orders of Lucian #227.
class StateChangeTile extends ConsumerStatefulWidget {
  final StateChange entry;
  final VoidCallback onTap;

  /// Whether the change just arrived, so it glows.
  final bool fresh;

  const StateChangeTile({
    super.key,
    required this.entry,
    required this.onTap,
    this.fresh = false,
  });

  @override
  ConsumerState<StateChangeTile> createState() => _StateChangeTileState();
}

class _StateChangeTileState extends ConsumerState<StateChangeTile> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final style = ref.watch(stateRowStyleProvider);
    final p = ChromePalette.of(context);
    final isDark = p.isDark;
    final loc = S.of(context);
    final entry = widget.entry;
    final selected = ref.watch(
      selectedStateChangeIdProvider.select((id) => id == entry.id),
    );
    final device = ref.watch(namesSourceProvider)
        ? ref.watch(
            connectedDevicesProvider.select(
              (devices) =>
                  devices.where((d) => d.deviceId == entry.deviceId).firstOrNull,
            ),
          )
        : null;
    final look = ManagerLook.of(entry.stateManagerType, loc);
    final lookInk = look.ink(isDark);
    final accent = mockAccent(isDark);
    final diff = DiffSummary.of(entry.diff);
    final ink = LogInk.of(
      isDark: isDark,
      muted: p.textMuted,
      error: mockDanger(isDark),
    );
    final ChangeSigns signs = (
      added: p.success,
      changed: isDark ? ColorTokens.warning : const Color(0xFF9A6700),
      removed: mockDanger(isDark),
    );
    final base = DefaultTextStyle.of(context).style.copyWith(height: 1.35);
    final muted = base.copyWith(fontSize: 12, color: p.textMuted);

    TextStyle mono(
      double size,
      Color color, [
      FontWeight weight = FontWeight.w500,
    ]) => chromeMono(
      context,
      size: size,
      color: color,
      weight: weight,
    ).copyWith(height: 1.35);

    final (platformIcon, brand) = device == null
        ? (null, null)
        : platformLook(device.platform, isDark: isDark);
    final platformName = switch (device?.platform) {
      null => null,
      'react_native' => 'RN',
      'flutter' => 'Flutter',
      'android' => 'Android',
      'ios' => 'iOS',
      final other => other,
    };
    final source = device == null
        ? null
        : '${device.appName} · ${device.deviceName}';
    final store = look.store;

    final action = entry.actionName.isEmpty
        ? [
            TextSpan(
              text: loc.stateNoActionName,
              style: TextStyle(color: p.textMuted, fontWeight: FontWeight.w500),
            ),
          ]
        : actionSpans(entry.actionName, ink, signs);
    final what = Text.rich(
      TextSpan(
        children: [
          if (store != null && !namesStore(entry.actionName, store))
            TextSpan(
              text: '$store  ',
              style: TextStyle(color: lookInk),
            ),
          ...action,
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: mono(style == 2 ? 12.5 : 13, p.text, FontWeight.w600),
    );

    final keys = entry.nextState.keys;
    final changeStyle = mono(12, p.text);
    final changeSpan = TextSpan(
      style: changeStyle,
      children: diff.isEmpty
          ? [
              TextSpan(
                text: keys.isEmpty
                    ? loc.stateNoneReported
                    : loc.stateKeysList(keys.take(8).join(', ')),
                style: TextStyle(color: p.textMuted),
              ),
            ]
          : changeSpans(entry.diff, ink, signs),
    );
    final changes = Text.rich(
      changeSpan,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: changeStyle,
    );

    final time = Text(
      _time.format(DateTime.fromMillisecondsSinceEpoch(entry.timestamp)),
      style: muted.copyWith(fontSize: 11.5, fontFeatures: _tabular),
    );
    final counts = diff.isEmpty
        ? null
        : _DiffCounts(diff: diff, signs: signs, plain: style != 0);

    const gap = WidgetSpan(child: SizedBox(width: 12));

    Widget pill({
      required IconData icon,
      required Color iconColor,
      required String text,
      required Color textColor,
      required FontWeight weight,
      Color? fill,
    }) => Container(
      width: _column,
      height: 20,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(6),
        border: fill == null ? Border.all(color: p.border) : null,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 11.5, color: iconColor),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: base.copyWith(
                fontSize: 11,
                height: 1.0,
                fontWeight: weight,
                color: textColor,
              ),
            ),
          ),
        ],
      ),
    );

    final cards = Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            pill(
              icon: look.icon,
              iconColor: lookInk,
              text: look.label,
              textColor: lookInk,
              weight: FontWeight.w700,
              fill: look.color.withValues(alpha: isDark ? 0.16 : 0.12),
            ),
            const SizedBox(width: 10),
            Expanded(child: what),
            if (counts != null) ...[const SizedBox(width: 10), counts],
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            if (device != null)
              pill(
                icon: platformIcon!,
                iconColor: brand!,
                text: platformName!,
                textColor: p.textMuted,
                weight: FontWeight.w600,
              )
            else
              const SizedBox(width: _column),
            const SizedBox(width: 10),
            Expanded(child: changes),
          ],
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            const SizedBox(width: _column + 10),
            Expanded(
              child: Text(
                source ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: muted,
              ),
            ),
            const SizedBox(width: 12),
            time,
          ],
        ),
      ],
    );

    final tiles = Row(
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: look.color.withValues(alpha: isDark ? 0.16 : 0.12),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: look.color.withValues(alpha: isDark ? 0.34 : 0.28),
            ),
          ),
          child: Icon(look.icon, size: 18, color: lookInk),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: look.label,
                            style: base.copyWith(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: lookInk,
                            ),
                          ),
                          if (store != null) ...[
                            const WidgetSpan(child: SizedBox(width: 8)),
                            TextSpan(text: store, style: mono(12, p.text)),
                          ],
                          if (platformIcon != null) ...[
                            gap,
                            WidgetSpan(
                              alignment: PlaceholderAlignment.middle,
                              child: Icon(platformIcon, size: 12, color: brand),
                            ),
                            const WidgetSpan(child: SizedBox(width: 5)),
                          ],
                          if (source != null) TextSpan(text: source),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: muted,
                    ),
                  ),
                  const SizedBox(width: 12),
                  time,
                ],
              ),
              const SizedBox(height: 5),
              Row(
                children: [
                  Expanded(
                    child: Text.rich(
                      TextSpan(children: [...action, gap, changeSpan]),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: mono(13, p.text, FontWeight.w600),
                    ),
                  ),
                  if (counts != null) ...[const SizedBox(width: 10), counts],
                ],
              ),
            ],
          ),
        ),
      ],
    );

    // Below 640px, as when the detail panel is open, the row keeps only the
    // glyphs, the action and the counts: the panel shows the rest.
    final line = LayoutBuilder(
      builder: (context, box) {
        final roomy = box.maxWidth >= 640;
        final manager = Row(
          children: [
            Icon(look.icon, size: 12, color: lookInk),
            if (roomy) ...[
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  look.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: base.copyWith(
                    fontSize: 11.5,
                    height: 1.0,
                    fontWeight: FontWeight.w700,
                    color: lookInk,
                  ),
                ),
              ),
            ],
          ],
        );
        return Row(
          children: [
            if (roomy) SizedBox(width: 86, child: time),
            SizedBox(
              width: roomy ? 104 : 24,
              child: roomy
                  ? manager
                  : Tooltip(message: look.label, child: manager),
            ),
            SizedBox(
              width: roomy && source != null ? 172 : 22,
              child: platformIcon == null
                  ? null
                  : roomy && source != null
                  ? Padding(
                      padding: const EdgeInsets.only(right: 12),
                      child: DeviceSource(
                        platform: device!.platform,
                        source: source,
                      ),
                    )
                  : Tooltip(
                      message: source ?? platformName!,
                      child: Icon(platformIcon, size: 12, color: brand),
                    ),
            ),
            if (roomy) ...[
              SizedBox(
                width: (box.maxWidth * 0.24).clamp(200, 300),
                child: what,
              ),
              const SizedBox(width: 12),
              Expanded(child: changes),
            ] else
              Expanded(child: what),
            if (counts != null) ...[const SizedBox(width: 10), counts],
          ],
        );
      },
    );

    Widget tile = TweenAnimationBuilder<double>(
      tween: Tween(begin: widget.fresh ? 1 : 0, end: 0),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 1400),
      curve: Curves.ease,
      child: switch (style) {
        1 => tiles,
        2 => line,
        _ => cards,
      },
      builder: (context, glow, child) {
        final wash = accent.withValues(alpha: 0.22 * glow);
        if (style == 2) {
          var fill = _hover ? p.hover : Colors.transparent;
          if (selected) {
            fill = Color.alphaBlend(
              accent.withValues(alpha: isDark ? 0.14 : 0.09),
              fill,
            );
          }
          return AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: Color.alphaBlend(wash, fill),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: selected
                    ? accent.withValues(alpha: 0.7)
                    : Colors.transparent,
              ),
            ),
            child: child,
          );
        }
        var fill = p.surface;
        if (_hover) fill = Color.alphaBlend(p.hover, fill);
        if (selected) {
          fill = Color.alphaBlend(
            accent.withValues(alpha: isDark ? 0.10 : 0.06),
            fill,
          );
        }
        return AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: style == 1
              ? const EdgeInsets.fromLTRB(9, 8, 12, 8)
              : const EdgeInsets.fromLTRB(12, 7, 12, 7),
          decoration: BoxDecoration(
            color: Color.alphaBlend(wash, fill),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected
                  ? accent
                  : _hover
                  ? p.textMuted.withValues(alpha: 0.5)
                  : p.border,
            ),
          ),
          child: child,
        );
      },
    );
    tile = FocusableTap(
      onTap: widget.onTap,
      radius: style == 2 ? 6 : 12,
      child: tile,
    );
    if (style != 2) {
      tile = Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: tile,
      );
    }

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Semantics(
        button: true,
        selected: selected,
        label: '${look.label} ${entry.actionName}',
        child: tile,
      ),
    );
  }
}

/// What a change added, changed and removed, as `+2 ~3 −1`: pills on the
/// cards, plain colored counts when [plain]. The signs carry the meaning
/// as well as the colors.
class _DiffCounts extends StatelessWidget {
  final DiffSummary diff;
  final ChangeSigns signs;
  final bool plain;

  const _DiffCounts({
    required this.diff,
    required this.signs,
    this.plain = false,
  });

  @override
  Widget build(BuildContext context) {
    final p = ChromePalette.of(context);
    final loc = S.of(context);
    final parts = [
      if (diff.added > 0)
        ('+${diff.added}', signs.added, loc.stateDiffAdded(diff.added)),
      if (diff.changed > 0)
        ('~${diff.changed}', signs.changed, loc.stateDiffChanged(diff.changed)),
      if (diff.removed > 0)
        ('−${diff.removed}', signs.removed, loc.stateDiffRemoved(diff.removed)),
    ];
    return Tooltip(
      message: parts.map((x) => x.$3).join(' · '),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (i, (text, color, _)) in parts.indexed) ...[
            if (i > 0) SizedBox(width: plain ? 8 : 4),
            if (plain)
              Text(
                text,
                style: chromeMono(
                  context,
                  size: 11.5,
                  color: color,
                  weight: FontWeight.w700,
                ).copyWith(height: 1.0),
              )
            else
              Container(
                height: 20,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: p.isDark ? 0.16 : 0.12),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  text,
                  style: chromeMono(
                    context,
                    size: 10.5,
                    color: color,
                    weight: FontWeight.w700,
                  ).copyWith(height: 1.0),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
