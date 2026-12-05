// Lucian UX/UI Prompt #072 · MIT License (c) 2026 Seokwoooo · https://lucianlabs.dev/uxui-prompt/#072
// Lucian UX/UI Prompt #166 · MIT License (c) 2026 Seokwoooo · https://lucianlabs.dev/uxui-prompt/#166
// Lucian UX/UI Prompt #227 · MIT License (c) 2026 Seokwoooo · https://lucianlabs.dev/uxui-prompt/#227
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../components/labels/device_source.dart';
import '../../../../core/preferences/stored_style.dart';
import '../../../../core/theme/chrome_palette.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../../models/log/log_entry.dart';
import '../../../mock_server/presentation/shared/mock_look.dart';
import '../shared/level_color.dart';
import 'log_message_spans.dart';

final _time = DateFormat('HH:mm:ss.SSS');
const _tabular = [FontFeature.tabularFigures()];

/// Width of the level and platform column that leads a card.
const _column = 80.0;

/// Which layout the Console rows use: 0 cards led by a column of level and
/// platform, 1 cards led by a level tile, 2 one-line rows.
final consoleRowStyleProvider = NotifierProvider<ConsoleRowStyle, int>(
  ConsoleRowStyle.new,
);

/// The layout picked for the Console rows; see [consoleRowStyleProvider].
class ConsoleRowStyle extends StoredStyle {
  @override
  String get key => 'consoleRowStyle';

  @override
  int get count => 3;
}

/// How tall a Console row is in [style], the gap to the next one included.
double consoleRowExtent(int style) => style == 2 ? 30 : 70;

/// One log in the Console list, laid out as [consoleRowStyleProvider] says:
/// the level in its color with its glyph, the message colored like code,
/// then the tag, the app and device and the time, quieter. Warnings and
/// errors sit on a faint wash of their color; a log that just arrived glows
/// for a moment like the new orders of Lucian #227.
class LogEntryContent extends ConsumerStatefulWidget {
  final LogEntry entry;
  final String? platform;

  /// "App · device" the log came from, when that device is known.
  final String? source;

  /// The identical logs in a row this one stands for, oldest first; empty
  /// when it stands for itself only.
  final List<LogEntry> run;

  /// Whether the log just arrived, so it glows.
  final bool fresh;

  /// The id of the picked log, if any.
  final ValueListenable<String?>? selection;

  const LogEntryContent({
    super.key,
    required this.entry,
    this.platform,
    this.source,
    this.run = const [],
    this.fresh = false,
    this.selection,
  });

  @override
  ConsumerState<LogEntryContent> createState() => _LogEntryContentState();
}

class _LogEntryContentState extends ConsumerState<LogEntryContent> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final style = ref.watch(consoleRowStyleProvider);
    final p = ChromePalette.of(context);
    final isDark = p.isDark;
    final loc = S.of(context);
    final entry = widget.entry;
    final level = entry.level;
    final ink = levelInk(level, isDark: isDark);
    final tint = levelColor(level);
    final accent = mockAccent(isDark);
    final loud = level == LogLevel.warn || level == LogLevel.error;
    final word = '${level.name[0].toUpperCase()}${level.name.substring(1)}';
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

    final (spans, more) = logMessageSpans(
      entry.message,
      LogInk.of(isDark: isDark, muted: p.textMuted, error: mockDanger(isDark)),
    );
    final message = Text.rich(
      TextSpan(children: spans),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: mono(
        style == 2 ? 12.5 : 13,
        level == LogLevel.debug ? p.textMuted : p.text,
      ),
    );

    final platform = widget.platform;
    final (platformIcon, brand) = platform == null
        ? (null, null)
        : platformLook(platform, isDark: isDark);
    final platformName = switch (platform) {
      null => null,
      'react_native' => 'RN',
      'flutter' => 'Flutter',
      'android' => 'Android',
      'ios' => 'iOS',
      final other => other,
    };
    final source = widget.source;
    final tag = entry.tag?.trim() ?? '';
    final dot = tag.lastIndexOf('.');
    List<InlineSpan> tagSpans(TextStyle style) => [
      if (dot > 0)
        TextSpan(
          text: tag.substring(0, dot + 1),
          style: style.copyWith(color: p.textMuted.withValues(alpha: 0.75)),
        ),
      TextSpan(text: dot > 0 ? tag.substring(dot + 1) : tag, style: style),
    ];

    final time = Text(
      _time.format(DateTime.fromMillisecondsSinceEpoch(entry.timestamp)),
      style: muted.copyWith(fontSize: 11.5, fontFeatures: _tabular),
    );

    final hints = [
      if (more > 0)
        _Hint(
          icon: LucideIcons.textAlignStart,
          text: '+$more',
          tooltip: loc.message,
        ),
      if (entry.metadata?.isNotEmpty ?? false)
        _Hint(icon: LucideIcons.braces, tooltip: loc.metadata),
      if (entry.stackTrace?.trim().isNotEmpty ?? false)
        _Hint(icon: LucideIcons.layers, tooltip: loc.stackTrace),
    ];
    final repeat = widget.run.length > 1 ? _RepeatCount(run: widget.run) : null;

    const gap = WidgetSpan(child: SizedBox(width: 12));
    WidgetSpan span(Widget child) =>
        WidgetSpan(alignment: PlaceholderAlignment.middle, child: child);

    Widget levelPill() => Container(
      width: _column,
      height: 20,
      decoration: BoxDecoration(
        color: tint.withValues(alpha: isDark ? 0.15 : 0.11),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(levelIcon(level), size: 11.5, color: ink),
          const SizedBox(width: 5),
          Text(
            word,
            style: base.copyWith(
              fontSize: 11,
              height: 1.0,
              fontWeight: FontWeight.w700,
              color: ink,
            ),
          ),
        ],
      ),
    );

    Widget platformPill() => Container(
      width: _column,
      height: 20,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: p.border),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(platformIcon, size: 11.5, color: brand),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              platformName!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: base.copyWith(
                fontSize: 11,
                height: 1.0,
                fontWeight: FontWeight.w600,
                color: p.textMuted,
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
            levelPill(),
            const SizedBox(width: 10),
            Expanded(child: message),
            if (repeat != null) ...[const SizedBox(width: 10), repeat],
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            if (platform != null)
              platformPill()
            else
              const SizedBox(width: _column),
            const SizedBox(width: 10),
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    if (tag.isNotEmpty) ...[
                      ...tagSpans(mono(11.5, p.text)),
                      if (source != null) gap,
                    ],
                    if (source != null) TextSpan(text: source),
                    for (final hint in hints) ...[gap, span(hint)],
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
      ],
    );

    final tiles = Row(
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: tint.withValues(alpha: isDark ? 0.16 : 0.12),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: tint.withValues(alpha: isDark ? 0.32 : 0.28),
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(levelIcon(level), size: 15, color: ink),
              const SizedBox(height: 4),
              Text(
                level.name,
                style: mono(9.5, ink, FontWeight.w700).copyWith(height: 1.0),
              ),
            ],
          ),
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
                          if (tag.isNotEmpty)
                            ...tagSpans(
                              base.copyWith(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: p.text,
                              ),
                            )
                          else
                            TextSpan(
                              text: word,
                              style: base.copyWith(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: ink,
                              ),
                            ),
                          if (platformIcon != null) ...[
                            gap,
                            span(Icon(platformIcon, size: 12, color: brand)),
                            const WidgetSpan(child: SizedBox(width: 5)),
                          ] else if (source != null)
                            gap,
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
                  Expanded(child: message),
                  for (final hint in hints) ...[
                    const SizedBox(width: 10),
                    hint,
                  ],
                  if (repeat != null) ...[const SizedBox(width: 10), repeat],
                ],
              ),
            ],
          ),
        ),
      ],
    );

    final line = Row(
      children: [
        SizedBox(width: 86, child: time),
        SizedBox(
          width: 72,
          child: Row(
            children: [
              Icon(levelIcon(level), size: 12, color: ink),
              const SizedBox(width: 5),
              Text(
                word,
                style: base.copyWith(
                  fontSize: 11.5,
                  height: 1.0,
                  fontWeight: FontWeight.w700,
                  color: ink,
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          width: source == null ? 20 : 160,
          child: platform == null
              ? null
              : source != null
              ? Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: DeviceSource(platform: platform, source: source),
                )
              : Tooltip(
                  message: platformName!,
                  child: Icon(platformIcon, size: 12, color: brand),
                ),
        ),
        SizedBox(
          width: 150,
          child: tag.isEmpty
              ? null
              : Tooltip(
                  message: tag,
                  child: Text.rich(
                    TextSpan(
                      children: tag.length > 22 && dot > 0
                          ? [TextSpan(text: '…${tag.substring(dot + 1)}')]
                          : tagSpans(mono(11.5, p.textMuted)),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: mono(11.5, p.textMuted),
                  ),
                ),
        ),
        const SizedBox(width: 12),
        Expanded(child: message),
        for (final hint in hints) ...[const SizedBox(width: 10), hint],
        if (repeat != null) ...[const SizedBox(width: 10), repeat],
      ],
    );

    Widget frame(String? picked) => TweenAnimationBuilder<double>(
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
        final on = picked == entry.id;
        final wash = accent.withValues(alpha: 0.22 * glow);
        if (style == 2) {
          var fill = loud
              ? tint.withValues(alpha: isDark ? 0.08 : 0.06)
              : Colors.transparent;
          if (_hover) fill = Color.alphaBlend(p.hover, fill);
          if (on) {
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
                color: on ? accent.withValues(alpha: 0.7) : Colors.transparent,
              ),
            ),
            child: child,
          );
        }
        var fill = loud
            ? Color.alphaBlend(
                tint.withValues(alpha: isDark ? 0.05 : 0.035),
                p.surface,
              )
            : p.surface;
        if (_hover) fill = Color.alphaBlend(p.hover, fill);
        if (on) {
          fill = Color.alphaBlend(
            accent.withValues(alpha: isDark ? 0.10 : 0.06),
            fill,
          );
        }
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: style == 1
                ? const EdgeInsets.fromLTRB(9, 8, 12, 8)
                : const EdgeInsets.fromLTRB(12, 8, 12, 8),
            decoration: BoxDecoration(
              color: Color.alphaBlend(wash, fill),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: on
                    ? accent
                    : _hover
                    ? p.textMuted.withValues(alpha: 0.5)
                    : p.border,
              ),
            ),
            child: child,
          ),
        );
      },
    );

    final selection = widget.selection;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: selection == null
          ? frame(null)
          : ValueListenableBuilder<String?>(
              valueListenable: selection,
              builder: (context, picked, _) => frame(picked),
            ),
    );
  }
}

/// A glyph, and sometimes a count, for what the detail panel holds beyond
/// the row: more lines, metadata, a stack trace.
class _Hint extends StatelessWidget {
  final IconData icon;
  final String? text;
  final String tooltip;

  const _Hint({required this.icon, this.text, required this.tooltip});

  @override
  Widget build(BuildContext context) {
    final p = ChromePalette.of(context);
    return Tooltip(
      message: tooltip,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: p.textMuted),
          if (text case final text?) ...[
            const SizedBox(width: 3),
            Text(
              text,
              style: DefaultTextStyle.of(context).style.copyWith(
                fontSize: 11.5,
                height: 1.0,
                fontFeatures: _tabular,
                color: p.textMuted,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// How many times a folded log ran, as a round pill; the tooltip says from
/// when to when.
class _RepeatCount extends StatelessWidget {
  final List<LogEntry> run;

  const _RepeatCount({required this.run});

  @override
  Widget build(BuildContext context) {
    final p = ChromePalette.of(context);
    String at(LogEntry e) =>
        _time.format(DateTime.fromMillisecondsSinceEpoch(e.timestamp));
    return Tooltip(
      message:
          '${S.of(context).consoleOccurrences}: ${run.length} · '
          '${at(run.first)} → ${at(run.last)}',
      child: Container(
        height: 20,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: p.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(LucideIcons.repeat2, size: 11, color: p.textMuted),
            const SizedBox(width: 4),
            Text(
              '${run.length}',
              style: chromeMono(
                context,
                size: 10.5,
                color: p.text,
                weight: FontWeight.w700,
              ).copyWith(height: 1.0),
            ),
          ],
        ),
      ),
    );
  }
}
