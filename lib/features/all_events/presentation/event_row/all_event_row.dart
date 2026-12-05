import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../components/inputs/focusable_tap.dart';
import '../../../../components/labels/device_source.dart';
import '../../../../core/preferences/stored_style.dart';
import '../../../../core/theme/chrome_palette.dart';
import '../../../../core/theme/color_tokens.dart';
import '../../../../core/utils/format/duration_format.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../../models/log/error_event.dart';
import '../../../mock_server/presentation/shared/mock_look.dart';
import '../../provider/all_events_provider.dart';
import '../buttons/icon_btn.dart';
import '../buttons/mini_icon_button.dart';
import 'event_kind_look.dart';
import 'event_row.dart';

final _time = DateFormat('HH:mm:ss.SSS');
const _tabular = [FontFeature.tabularFigures()];

/// A gap between two events at least this long reads as a pause: the
/// timeline's rail between them is dashed.
const _pauseMs = 1000;

/// Which layout the All Events rows use: 0 a timeline down one rail, 1 an
/// agenda by the minute, 2 the one-line rows with a kind pill, 3 a
/// conversation, each device speaking in bubbles.
final allEventRowStyleProvider = NotifierProvider<AllEventRowStyle, int>(
  AllEventRowStyle.new,
);

/// The layout picked for the All Events rows; see [allEventRowStyleProvider].
class AllEventRowStyle extends StoredStyle {
  @override
  String get key => 'allEventsRowStyle';

  @override
  int get count => 4;
}

/// How tall an All Events row is in [style].
double allEventRowExtent(int style) => switch (style) {
  1 || 3 => 40,
  2 => 44,
  _ => 58,
};

/// One event in the All Events list, laid out as [allEventRowStyleProvider]
/// says. The timeline, the agenda and the conversation read the events
/// around it: the timeline marks how long the app went quiet before and
/// after, the agenda prints each minute once, on the first event in it, and
/// the conversation gathers a device's run of events under one avatar.
class AllEventRow extends ConsumerWidget {
  final UnifiedEvent event;

  /// The event just before this one in time, if any.
  final UnifiedEvent? previous;

  /// The event just after this one in time, if any.
  final UnifiedEvent? next;

  /// Whether older events sit above this one, as when the list runs oldest
  /// first.
  final bool olderAbove;
  final bool isSelected;
  final String? platform;

  /// "App · device" the event came from, when that device is known.
  final String? source;
  final VoidCallback onTap;
  final VoidCallback onCopyTitle;

  const AllEventRow({
    super.key,
    required this.event,
    this.previous,
    this.next,
    this.olderAbove = true,
    required this.isSelected,
    this.platform,
    this.source,
    required this.onTap,
    required this.onCopyTitle,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = ref.watch(allEventRowStyleProvider);
    if (style == 2) {
      return EventRow(
        event: event,
        isSelected: isSelected,
        showDetail: false,
        platform: platform,
        source: source,
        onTap: onTap,
        onCopyTitle: onCopyTitle,
      );
    }
    if (style == 1) return _AgendaRow(row: this);
    if (style == 3) return _ChatRow(row: this);
    return _TimelineRow(row: this);
  }
}

/// Copy at the end of a row, shown while the row is hovered or picked; its
/// room stays reserved so the row doesn't shift.
class _HoverCopy extends StatelessWidget {
  final bool shown;
  final VoidCallback onTap;

  const _HoverCopy({required this.shown, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Visibility(
      visible: shown,
      maintainSize: true,
      maintainAnimation: true,
      maintainState: true,
      child: MiniIconButton(
        icon: LucideIcons.copy,
        tooltip: S.of(context).copy,
        onTap: onTap,
      ),
    );
  }
}

/// The hairline under a row that sets it off from the next, from [from] to
/// [right] short of the row's end, left open across [gap] where the
/// timeline's rail runs through.
class _RowRule extends CustomPainter {
  final Color color;
  final double from;
  final double right;
  final (double, double)? gap;

  const _RowRule({
    required this.color,
    this.from = 0,
    this.right = 0,
    this.gap,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height - 0.5;
    final to = size.width - right;
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    final gap = this.gap;
    if (gap == null) {
      canvas.drawLine(Offset(from, y), Offset(to, y), paint);
      return;
    }
    canvas
      ..drawLine(Offset(from, y), Offset(gap.$1, y), paint)
      ..drawLine(Offset(gap.$2, y), Offset(to, y), paint);
  }

  @override
  bool shouldRepaint(_RowRule old) =>
      old.color != color ||
      old.from != from ||
      old.right != right ||
      old.gap != gap;
}

/// Style A: the events strung down one rail. Each sits on the rail as a
/// node with its kind's glyph; on the left, when it happened and how long
/// after the event before; the rail turns dashed across a pause of a second
/// or more, so bursts and quiet spells show at a glance. A hairline under
/// each event, faint and open where the rail passes, keeps its time with
/// its lines.
class _TimelineRow extends StatefulWidget {
  final AllEventRow row;

  const _TimelineRow({required this.row});

  @override
  State<_TimelineRow> createState() => _TimelineRowState();
}

class _TimelineRowState extends State<_TimelineRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final row = widget.row;
    final e = row.event;
    final p = ChromePalette.of(context);
    final loc = S.of(context);
    final look = EventKindLook.of(e, loc, isDark: p.isDark);
    final accent = mockAccent(p.isDark);
    final selected = row.isSelected;
    final base = DefaultTextStyle.of(context).style;
    final since = row.previous == null
        ? null
        : math.max(0, e.timestamp - row.previous!.timestamp);
    final until = row.next == null
        ? null
        : math.max(0, row.next!.timestamp - e.timestamp);
    final (platformIcon, brand) = row.platform == null
        ? (null, null)
        : platformLook(row.platform!, isDark: p.isDark);
    final where = eventContext(e, loc);

    final gutter = SizedBox(
      width: 92,
      child: Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              _time.format(DateTime.fromMillisecondsSinceEpoch(e.timestamp)),
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.fade,
              style: chromeMono(
                context,
                size: 11.5,
                color: p.text,
              ).copyWith(height: 1.3, fontFeatures: _tabular),
            ),
            const SizedBox(height: 5),
            if (since != null)
              Text(
                '+${formatDuration(since)}',
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.fade,
                style: base.copyWith(
                  fontSize: 11,
                  height: 1.2,
                  fontFeatures: _tabular,
                  color: since >= _pauseMs
                      ? p.text
                      : p.textMuted.withValues(alpha: 0.85),
                  fontWeight: since >= _pauseMs
                      ? FontWeight.w600
                      : FontWeight.w400,
                ),
              ),
          ],
        ),
      ),
    );

    final hasOlder = row.previous != null;
    final hasNewer = row.next != null;
    final olderPause = since != null && since >= _pauseMs;
    final newerPause = until != null && until >= _pauseMs;
    const nodeY = 19.0;
    const node = 22.0;
    final rail = SizedBox(
      width: 34,
      child: CustomPaint(
        painter: _RailPainter(
          color: p.border,
          nodeY: nodeY,
          clear: node / 2 + 2,
          up: row.olderAbove ? hasOlder : hasNewer,
          down: row.olderAbove ? hasNewer : hasOlder,
          dashUp: row.olderAbove ? olderPause : newerPause,
          dashDown: row.olderAbove ? newerPause : olderPause,
        ),
        child: Align(
          alignment: Alignment.topCenter,
          child: Padding(
            padding: const EdgeInsets.only(top: nodeY - node / 2),
            child: Tooltip(
              message: look.name,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                width: node,
                height: node,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: look.tint.withValues(alpha: p.isDark ? 0.16 : 0.12),
                  border: Border.all(
                    color: selected
                        ? accent
                        : look.tint.withValues(alpha: p.isDark ? 0.5 : 0.45),
                    width: selected ? 1.5 : 1,
                  ),
                ),
                child: Icon(look.icon, size: 11, color: look.ink),
              ),
            ),
          ),
        ),
      ),
    );

    final content = Padding(
      padding: const EdgeInsets.fromLTRB(10, 7, 4, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text.rich(
                  TextSpan(children: eventTitleSpans(e, loc, p)),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: chromeMono(
                    context,
                    size: 13,
                    color: p.text,
                  ).copyWith(height: 1.35),
                ),
              ),
              const SizedBox(width: 12),
              EventOutcome(event: e, look: look),
              const SizedBox(width: 4),
              _HoverCopy(shown: _hover || selected, onTap: row.onCopyTitle),
            ],
          ),
          const SizedBox(height: 2),
          Text.rich(
            TextSpan(
              children: [
                if (platformIcon != null) ...[
                  WidgetSpan(
                    alignment: PlaceholderAlignment.middle,
                    child: Icon(platformIcon, size: 12, color: brand),
                  ),
                  const WidgetSpan(child: SizedBox(width: 5)),
                ],
                if (row.source != null) TextSpan(text: row.source),
                if (where.isNotEmpty) ...[
                  const WidgetSpan(child: SizedBox(width: 12)),
                  TextSpan(
                    text: where,
                    style: chromeMono(context, size: 11.5, color: p.textMuted),
                  ),
                ],
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: base.copyWith(
              fontSize: 12,
              height: 1.35,
              color: p.textMuted,
            ),
          ),
        ],
      ),
    );

    var wash = _hover ? p.hover : Colors.transparent;
    if (selected) {
      wash = Color.alphaBlend(
        accent.withValues(alpha: p.isDark ? 0.12 : 0.07),
        wash,
      );
    }
    const railX = 6 + 92 + 34 / 2;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Semantics(
        button: true,
        selected: selected,
        label: '${look.name} ${e.title}',
        child: FocusableTap(
          onTap: row.onTap,
          radius: 8,
          child: CustomPaint(
            foregroundPainter: _RowRule(
              color: ColorTokens.hairline(context).withValues(alpha: 0.03),
              from: 12,
              right: 10,
              gap: (railX - 7, railX + 7),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(width: 6),
                gutter,
                rail,
                Expanded(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    margin: const EdgeInsets.only(top: 3, bottom: 3, right: 10),
                    decoration: BoxDecoration(
                      color: wash,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: selected
                            ? accent.withValues(alpha: 0.55)
                            : Colors.transparent,
                      ),
                    ),
                    child: content,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The timeline's rail through one row: a line above and below the node,
/// kept clear of it, solid or dashed.
class _RailPainter extends CustomPainter {
  final Color color;
  final double nodeY;
  final double clear;
  final bool up;
  final bool down;
  final bool dashUp;
  final bool dashDown;

  const _RailPainter({
    required this.color,
    required this.nodeY,
    required this.clear,
    required this.up,
    required this.down,
    required this.dashUp,
    required this.dashDown,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final x = size.width / 2;
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.5;
    void line(double from, double to, bool dashed) {
      if (to <= from) return;
      if (!dashed) {
        canvas.drawLine(Offset(x, from), Offset(x, to), paint);
        return;
      }
      for (var y = from; y < to; y += 6) {
        canvas.drawLine(Offset(x, y), Offset(x, math.min(y + 3, to)), paint);
      }
    }

    if (up) line(0, nodeY - clear, dashUp);
    if (down) line(nodeY + clear, size.height, dashDown);
  }

  @override
  bool shouldRepaint(_RailPainter old) =>
      old.color != color ||
      old.nodeY != nodeY ||
      old.clear != clear ||
      old.up != up ||
      old.down != down ||
      old.dashUp != dashUp ||
      old.dashDown != dashDown;
}

/// Style B: an agenda. The minute is printed once, large and light, on
/// the first event in it; each event gives its second, its kind's glyph,
/// its title and, quietly after it, where in the app it came from, with
/// how it ended and the device at the end. A faint rule closes each minute.
/// Color stays on the glyph and the ending, so a run of errors doesn't turn
/// the list red.
class _AgendaRow extends StatefulWidget {
  final AllEventRow row;

  const _AgendaRow({required this.row});

  @override
  State<_AgendaRow> createState() => _AgendaRowState();
}

class _AgendaRowState extends State<_AgendaRow> {
  bool _hover = false;

  static final _minute = DateFormat('HH:mm');
  static final _second = DateFormat('ss.SSS');

  @override
  Widget build(BuildContext context) {
    final row = widget.row;
    final e = row.event;
    final p = ChromePalette.of(context);
    final loc = S.of(context);
    final look = EventKindLook.of(e, loc, isDark: p.isDark);
    final accent = mockAccent(p.isDark);
    final selected = row.isSelected;
    final above = row.olderAbove ? row.previous : row.next;
    final below = row.olderAbove ? row.next : row.previous;
    int minuteOf(UnifiedEvent x) => x.timestamp ~/ 60000;
    final opensMinute = above == null || minuteOf(above) != minuteOf(e);
    final closesMinute = below != null && minuteOf(below) != minuteOf(e);
    final at = DateTime.fromMillisecondsSinceEpoch(e.timestamp);
    final where = eventContext(e, loc);
    final base = DefaultTextStyle.of(context).style;
    final title = switch (e.rawData) {
      ErrorEvent err => [TextSpan(text: err.message.split('\n').first)],
      _ => eventTitleSpans(e, loc, p),
    };

    var fill = _hover ? p.hover : Colors.transparent;
    if (selected) {
      fill = Color.alphaBlend(
        accent.withValues(alpha: p.isDark ? 0.12 : 0.08),
        fill,
      );
    }

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Semantics(
        button: true,
        selected: selected,
        label: '${look.name} ${e.title}',
        child: FocusableTap(
          onTap: row.onTap,
          radius: 8,
          child: CustomPaint(
            foregroundPainter: closesMinute
                ? _RowRule(
                    color: ColorTokens.hairline(context),
                    from: 16,
                    right: 16,
                  )
                : null,
            child: Row(
              children: [
                SizedBox(
                  width: 92,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 22),
                    child: opensMinute
                        ? Text(
                            _minute.format(at),
                            maxLines: 1,
                            softWrap: false,
                            style: base.copyWith(
                              fontSize: 21,
                              height: 1,
                              fontWeight: FontWeight.w300,
                              letterSpacing: -0.3,
                              color: p.text,
                              fontFeatures: _tabular,
                            ),
                          )
                        : null,
                  ),
                ),
                Expanded(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    margin: const EdgeInsets.only(right: 10, top: 3, bottom: 3),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      color: fill,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: selected
                            ? accent.withValues(alpha: 0.6)
                            : Colors.transparent,
                      ),
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 50,
                          child: Text(
                            _second.format(at),
                            maxLines: 1,
                            softWrap: false,
                            style: base.copyWith(
                              fontSize: 12,
                              color: p.textMuted,
                              fontFeatures: _tabular,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Tooltip(
                          message: look.name,
                          child: Icon(look.icon, size: 14, color: look.ink),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text.rich(
                            TextSpan(
                              children: [
                                ...title,
                                if (where.isNotEmpty) ...[
                                  const WidgetSpan(child: SizedBox(width: 10)),
                                  TextSpan(
                                    text: where,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w400,
                                      color: p.textMuted,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: base.copyWith(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w500,
                              color: p.text,
                            ),
                          ),
                        ),
                        if (row.platform != null && row.source != null) ...[
                          const SizedBox(width: 16),
                          SizedBox(
                            width: 168,
                            child: DeviceSource(
                              platform: row.platform!,
                              source: row.source!,
                            ),
                          ),
                        ],
                        const SizedBox(width: 16),
                        EventOutcome(event: e, look: look),
                        const SizedBox(width: 4),
                        _HoverCopy(
                          shown: _hover || selected,
                          onTap: row.onCopyTitle,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Style D: a conversation. Each device speaks in bubbles: a run of its
/// events sits under one avatar, the device's glyph in its brand color,
/// with the bubbles' inner corners pinched where they meet. A bubble holds
/// the kind's glyph, the title, where in the app it came from and how it
/// ended, with the time just after it. Errors and warnings sit on a faint
/// wash of their color.
class _ChatRow extends StatefulWidget {
  final AllEventRow row;

  const _ChatRow({required this.row});

  @override
  State<_ChatRow> createState() => _ChatRowState();
}

class _ChatRowState extends State<_ChatRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final row = widget.row;
    final e = row.event;
    final p = ChromePalette.of(context);
    final loc = S.of(context);
    final look = EventKindLook.of(e, loc, isDark: p.isDark);
    final accent = mockAccent(p.isDark);
    final selected = row.isSelected;
    final above = row.olderAbove ? row.previous : row.next;
    final below = row.olderAbove ? row.next : row.previous;
    final joinedUp = above != null && above.deviceId == e.deviceId;
    final joinedDown = below != null && below.deviceId == e.deviceId;
    final (platformIcon, brand) = row.platform == null
        ? (null, null)
        : platformLook(row.platform!, isDark: p.isDark);
    final hue = brand ?? p.textMuted;
    final where = eventContext(e, loc);
    final base = DefaultTextStyle.of(context).style;
    final title = switch (e.rawData) {
      ErrorEvent err => [TextSpan(text: err.message.split('\n').first)],
      _ => eventTitleSpans(e, loc, p),
    };
    final wash = switch (e.rawData) {
      ErrorEvent(severity: ErrorSeverity.info) => null,
      ErrorEvent() => look.tint,
      _ => null,
    };

    var fill = wash == null
        ? (p.isDark ? const Color(0x0DFFFFFF) : const Color(0x0C1F2328))
        : wash.withValues(alpha: p.isDark ? 0.11 : 0.08);
    if (_hover) fill = Color.alphaBlend(p.hover, fill);
    if (selected) {
      fill = Color.alphaBlend(
        accent.withValues(alpha: p.isDark ? 0.14 : 0.10),
        fill,
      );
    }
    const round = Radius.circular(14);
    const pinched = Radius.circular(5);

    final bubble = AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      height: 34,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.only(
          topLeft: joinedUp ? pinched : round,
          bottomLeft: joinedDown ? pinched : round,
          topRight: round,
          bottomRight: round,
        ),
        border: Border.all(
          color: selected ? accent.withValues(alpha: 0.6) : Colors.transparent,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Tooltip(
            message: look.name,
            child: Icon(look.icon, size: 13, color: look.ink),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text.rich(
              TextSpan(
                children: [
                  ...title,
                  if (where.isNotEmpty) ...[
                    const WidgetSpan(child: SizedBox(width: 10)),
                    TextSpan(
                      text: where,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w400,
                        color: p.textMuted,
                      ),
                    ),
                  ],
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: base.copyWith(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: p.text,
              ),
            ),
          ),
          const SizedBox(width: 12),
          EventOutcome(event: e, look: look),
        ],
      ),
    );

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Semantics(
        button: true,
        selected: selected,
        label: '${look.name} ${e.title}',
        child: FocusableTap(
          onTap: row.onTap,
          radius: 14,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: [
                SizedBox(
                  width: 26,
                  child: joinedUp || row.source == null
                      ? null
                      : Tooltip(
                          message: row.source ?? '',
                          child: Container(
                            width: 26,
                            height: 26,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: hue.withValues(
                                alpha: p.isDark ? 0.18 : 0.13,
                              ),
                            ),
                            child: Icon(
                              platformIcon ?? LucideIcons.smartphone,
                              size: 13,
                              color: hue,
                            ),
                          ),
                        ),
                ),
                const SizedBox(width: 10),
                Flexible(child: bubble),
                const SizedBox(width: 10),
                Text(
                  _time.format(
                    DateTime.fromMillisecondsSinceEpoch(e.timestamp),
                  ),
                  maxLines: 1,
                  softWrap: false,
                  style: base.copyWith(
                    fontSize: 11,
                    color: p.textMuted,
                    fontFeatures: _tabular,
                  ),
                ),
                if (!joinedUp && row.source != null) ...[
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 180),
                    child: Text(
                      row.source!,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      style: base.copyWith(fontSize: 11, color: p.textMuted),
                    ),
                  ),
                ],
                const SizedBox(width: 4),
                _HoverCopy(shown: _hover || selected, onTap: row.onCopyTitle),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Picks the rows' layout from a menu, as the other pages' pickers do.
class AllEventRowStylePicker extends ConsumerWidget {
  const AllEventRowStylePicker({super.key});

  static const _styles = [
    (LucideIcons.gitCommitVertical, 'A'),
    (LucideIcons.calendarClock, 'B'),
    (LucideIcons.rows3, 'C'),
    (LucideIcons.messagesSquare, 'D'),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = ref.watch(allEventRowStyleProvider);
    return MenuAnchor(
      menuChildren: [
        for (final (i, (icon, label)) in _styles.indexed)
          MenuItemButton(
            leadingIcon: Icon(icon, size: 14),
            trailingIcon: i == style
                ? const Icon(LucideIcons.check, size: 14)
                : null,
            onPressed: () => ref.read(allEventRowStyleProvider.notifier).set(i),
            child: Text(label),
          ),
      ],
      builder: (context, controller, _) => IconBtn(
        icon: _styles[style].$1,
        tooltip: S.of(context).layoutTitle,
        onTap: () => controller.isOpen ? controller.close() : controller.open(),
      ),
    );
  }
}
