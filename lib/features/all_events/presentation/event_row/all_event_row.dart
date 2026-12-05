import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../components/inputs/focusable_tap.dart';
import '../../../../core/theme/chrome_palette.dart';
import '../../../../core/utils/format/duration_format.dart';
import '../../../../l10n/generated/app_localizations.dart';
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

/// The lanes of the lane layout, left to right.
const _laneOrder = [
  EventType.log,
  EventType.network,
  EventType.state,
  EventType.storage,
  EventType.display,
  EventType.asyncOp,
  EventType.error,
];

/// The kinds of event the list holds as filtered, which the lane layout
/// gives a lane each.
final _laneKindsProvider = Provider<Set<EventType>>(
  (ref) => {for (final e in ref.watch(filteredAllEventsProvider).items) e.type},
);

/// Which layout the All Events rows use: 0 a timeline down one rail, 1 a
/// lane per kind of event, 2 the one-line rows with a kind pill.
final allEventRowStyleProvider = NotifierProvider<AllEventRowStyle, int>(
  AllEventRowStyle.new,
);

/// The layout picked for the All Events rows; see [allEventRowStyleProvider].
class AllEventRowStyle extends Notifier<int> {
  @override
  int build() => 0;

  void set(int style) => state = style;
}

/// How tall an All Events row is in [style].
double allEventRowExtent(int style) => switch (style) {
  1 => 32,
  2 => 44,
  _ => 58,
};

/// One event in the All Events list, laid out as [allEventRowStyleProvider]
/// says. The timeline and lane layouts read the events around it: the
/// timeline marks how long the app went quiet before and after, the lanes
/// line up with the rows above and below.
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
        onTap: onTap,
        onCopyTitle: onCopyTitle,
      );
    }
    if (style == 1) {
      final held = ref.watch(_laneKindsProvider);
      return _LaneRow(
        row: this,
        lanes: [
          for (final type in _laneOrder)
            if (held.contains(type)) type,
        ],
      );
    }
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

/// Style A: the events strung down one rail. Each sits on the rail as a
/// node with its kind's glyph; on the left, when it happened and how long
/// after the event before; the rail turns dashed across a pause of a second
/// or more, so bursts and quiet spells show at a glance.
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

/// Style B: a lane per kind of event, running down the list, each event
/// marked in its kind's lane, so the order in which the app logged,
/// fetched, changed state and wrote storage reads straight down the
/// screen.
class _LaneRow extends StatefulWidget {
  final AllEventRow row;
  final List<EventType> lanes;

  const _LaneRow({required this.row, required this.lanes});

  @override
  State<_LaneRow> createState() => _LaneRowState();
}

class _LaneRowState extends State<_LaneRow> {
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
    final (platformIcon, brand) = row.platform == null
        ? (null, null)
        : platformLook(row.platform!, isDark: p.isDark);

    var fill = _hover ? p.hover : Colors.transparent;
    if (selected) {
      fill = Color.alphaBlend(
        accent.withValues(alpha: p.isDark ? 0.14 : 0.09),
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
          radius: 6,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            margin: const EdgeInsets.symmetric(horizontal: 6),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: fill,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: selected
                    ? accent.withValues(alpha: 0.7)
                    : Colors.transparent,
              ),
            ),
            child: LayoutBuilder(
              builder: (context, box) {
                final narrow = box.maxWidth < 700;
                final lane = narrow ? 17.0 : 22.0;
                final marker = narrow ? 14.0 : 16.0;
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: 96,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          _time.format(
                            DateTime.fromMillisecondsSinceEpoch(e.timestamp),
                          ),
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.fade,
                          style: chromeMono(
                            context,
                            size: 11.5,
                            color: p.textMuted,
                          ).copyWith(fontFeatures: _tabular),
                        ),
                      ),
                    ),
                    for (final type in widget.lanes)
                      SizedBox(
                        width: lane,
                        child: CustomPaint(
                          painter: _LanePainter(
                            color: p.border.withValues(alpha: 0.75),
                            clear: type == e.type ? marker / 2 + 2 : 0,
                          ),
                          child: type != e.type
                              ? null
                              : Center(
                                  child: Tooltip(
                                    message: look.name,
                                    child: Container(
                                      width: marker,
                                      height: marker,
                                      decoration: BoxDecoration(
                                        color: look.tint.withValues(
                                          alpha: p.isDark ? 0.2 : 0.14,
                                        ),
                                        borderRadius: BorderRadius.circular(4),
                                        border: Border.all(
                                          color: look.tint.withValues(
                                            alpha: p.isDark ? 0.55 : 0.5,
                                          ),
                                        ),
                                      ),
                                      child: Icon(
                                        look.icon,
                                        size: marker - 6,
                                        color: look.ink,
                                      ),
                                    ),
                                  ),
                                ),
                        ),
                      ),
                    const SizedBox(width: 12),
                    SizedBox(
                      width: 18,
                      child: platformIcon == null
                          ? null
                          : Tooltip(
                              message: row.source ?? '',
                              child: Icon(platformIcon, size: 12, color: brand),
                            ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text.rich(
                          TextSpan(children: eventTitleSpans(e, loc, p)),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: chromeMono(context, size: 12.5, color: p.text),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Center(
                      child: EventOutcome(event: e, look: look),
                    ),
                    const SizedBox(width: 4),
                    Center(
                      child: _HoverCopy(
                        shown: _hover || selected,
                        onTap: row.onCopyTitle,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// A lane's guide down one row, kept clear of the row's marker.
class _LanePainter extends CustomPainter {
  final Color color;
  final double clear;

  const _LanePainter({required this.color, required this.clear});

  @override
  void paint(Canvas canvas, Size size) {
    final x = size.width / 2;
    final mid = size.height / 2;
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    if (clear == 0) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
      return;
    }
    canvas
      ..drawLine(Offset(x, 0), Offset(x, mid - clear), paint)
      ..drawLine(Offset(x, mid + clear), Offset(x, size.height), paint);
  }

  @override
  bool shouldRepaint(_LanePainter old) =>
      old.color != color || old.clear != clear;
}

/// Picks the rows' layout from a menu, as the other pages' pickers do.
class AllEventRowStylePicker extends ConsumerWidget {
  const AllEventRowStylePicker({super.key});

  static const _styles = [
    (LucideIcons.gitCommitVertical, 'A'),
    (LucideIcons.columns3, 'B'),
    (LucideIcons.rows3, 'C'),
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
