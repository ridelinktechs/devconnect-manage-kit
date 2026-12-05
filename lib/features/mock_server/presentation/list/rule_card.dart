// Lucian UX/UI Prompt #227 · MIT License (c) 2026 Seokwoooo · https://lucianlabs.dev/uxui-prompt/#227
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/chrome_palette.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../../models/round/mock_entry.dart';
import '../../../settings/presentation/controls/stretch_switch.dart';
import '../../../settings/presentation/shared/focus_ring.dart';
import '../shared/mock_look.dart';

final _time = DateFormat('HH:mm:ss');

/// One rule in the Mock Server list, as a bordered card: the status it
/// answers on a tile, the name over the method and URL pattern it matches,
/// the requests it answered, then its switch. Selecting it outlines the
/// card in purple; a new hit makes it glow for a moment, like the new
/// orders of Lucian #227.
class RuleCard extends StatefulWidget {
  final MockRule rule;
  final bool selected;

  /// Requests the device answered with this rule, and when the last was.
  final int hits;
  final int? lastHitAt;
  final VoidCallback onTap;
  final ValueChanged<bool> onToggle;

  const RuleCard({
    super.key,
    required this.rule,
    required this.selected,
    required this.hits,
    this.lastHitAt,
    required this.onTap,
    required this.onToggle,
  });

  @override
  State<RuleCard> createState() => _RuleCardState();
}

class _RuleCardState extends State<RuleCard> {
  bool _hover = false;
  int _glow = 0;

  @override
  void didUpdateWidget(RuleCard old) {
    super.didUpdateWidget(old);
    if (widget.hits > old.hits) _glow++;
  }

  @override
  Widget build(BuildContext context) {
    final p = ChromePalette.of(context);
    final loc = S.of(context);
    final rule = widget.rule;
    final on = rule.enabled;
    final accent = mockAccent(p.isDark);
    final md = rule.metadata ?? const <String, dynamic>{};
    final delay = (md['delayMs'] as num?)?.toInt() ?? 0;
    final scope = md['scope'];
    final ids = scope is Map && scope['deviceIds'] is List
        ? (scope['deviceIds'] as List).length
        : 0;
    final expires = md['expiresAt'] is String
        ? DateTime.tryParse(md['expiresAt'] as String)
        : null;
    final name = rule.name.trim().isEmpty ? loc.mockUnnamedRule : rule.name;
    final status = rule.statusCode;
    final base = DefaultTextStyle.of(context).style;

    Widget condition(IconData icon, String tip, {Color? ink}) => Tooltip(
      message: tip,
      child: Icon(icon, size: 12, color: ink ?? p.textMuted),
    );

    final tile = Tooltip(
      message: '$status ${statusReason(status)}'.trim(),
      child: Container(
        width: 42,
        height: 42,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: on
              ? statusTint(status).withValues(alpha: p.isDark ? 0.18 : 0.12)
              : p.selected,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          '$status',
          style: chromeMono(
            context,
            size: 13,
            color: on ? statusInk(status, isDark: p.isDark) : p.textMuted,
            weight: FontWeight.w800,
          ),
        ),
      ),
    );

    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: base.copyWith(
            fontSize: 13.5,
            height: 1.35,
            fontWeight: FontWeight.w600,
            color: p.text,
          ),
        ),
        const SizedBox(height: 3),
        Row(
          children: [
            Expanded(
              child: Row(
                children: [
                  Text(
                    rule.method.toUpperCase(),
                    style: chromeMono(
                      context,
                      size: 11,
                      color: methodInk(rule.method, isDark: p.isDark),
                      weight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      rule.urlPattern.isEmpty ? '—' : rule.urlPattern,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: chromeMono(
                        context,
                        size: 11.5,
                        color: p.textMuted,
                      ),
                    ),
                  ),
                  for (final c in [
                    if (delay > 0)
                      condition(
                        LucideIcons.timer,
                        loc.mockAnswersAfter(formatDelay(delay)),
                      ),
                    if (ids > 0)
                      condition(
                        LucideIcons.smartphone,
                        loc.mockOnlyOnDevices(ids),
                      ),
                    if (expires != null)
                      expires.isBefore(DateTime.now())
                          ? condition(
                              LucideIcons.clock3,
                              loc.mockExpiredTip(md['expiresAt']),
                              ink: mockDanger(p.isDark),
                            )
                          : condition(
                              LucideIcons.clock3,
                              loc.mockAnswersUntil(md['expiresAt']),
                            ),
                  ]) ...[const SizedBox(width: 7), c],
                ],
              ),
            ),
            if (widget.hits > 0) ...[
              const SizedBox(width: 10),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 96),
                child: _Hits(hits: widget.hits, lastHitAt: widget.lastHitAt!),
              ),
            ],
          ],
        ),
      ],
    );

    var fill = p.surface;
    if (_hover) fill = Color.alphaBlend(p.hover, fill);
    if (widget.selected) {
      fill = Color.alphaBlend(
        accent.withValues(alpha: p.isDark ? 0.10 : 0.06),
        fill,
      );
    }
    final edge = widget.selected
        ? accent
        : _hover
        ? p.textMuted.withValues(alpha: 0.5)
        : p.border;

    return FocusRing(
      onTap: widget.onTap,
      radius: 12,
      selected: widget.selected,
      label: name,
      onHover: (v) => setState(() => _hover = v),
      child: TweenAnimationBuilder<double>(
        key: ValueKey(_glow),
        tween: Tween(begin: _glow == 0 ? 0 : 1, end: 0),
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 1400),
        curve: Curves.ease,
        builder: (context, glow, child) => AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.fromLTRB(10, 10, 12, 10),
          decoration: BoxDecoration(
            color: Color.alphaBlend(
              accent.withValues(alpha: 0.22 * glow),
              fill,
            ),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: edge),
          ),
          child: child,
        ),
        child: Row(
          children: [
            tile,
            const SizedBox(width: 12),
            Expanded(
              child: Opacity(opacity: on ? 1 : 0.5, child: details),
            ),
            const SizedBox(width: 12),
            StretchSwitch(
              value: on,
              onChanged: widget.onToggle,
              label: on ? loc.mockPauseRule(name) : loc.mockTurnOnRule(name),
            ),
          ],
        ),
      ),
    );
  }
}

/// How many requests the device answered with the rule, after a green dot,
/// with the time of the last one in the tooltip.
class _Hits extends StatelessWidget {
  final int hits;
  final int lastHitAt;

  const _Hits({required this.hits, required this.lastHitAt});

  @override
  Widget build(BuildContext context) {
    final p = ChromePalette.of(context);
    return Tooltip(
      message: S
          .of(context)
          .mockLastHitAt(
            _time.format(DateTime.fromMillisecondsSinceEpoch(lastHitAt)),
          ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 5,
            height: 5,
            decoration: BoxDecoration(shape: BoxShape.circle, color: p.success),
          ),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              S.of(context).mockHits(hits),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: DefaultTextStyle.of(context).style.copyWith(
                fontSize: 11.5,
                height: 1.3,
                color: p.text,
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
