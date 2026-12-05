import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/theme/chrome_palette.dart';
import '../../../core/theme/color_tokens.dart';
import '../../../core/utils/format/color_values.dart';
import '../../../core/utils/ui/toast_utils.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../misc/color_sample.dart';
import '../json_paths.dart';

/// One line of a JSON tree: a key and its value, or the "show more" after
/// a container's shown children.
class JsonLine {
  /// Map key or list index; null for the root.
  final Object? key;
  final Object? value;
  final String path;
  final int depth;

  /// Whether a container is open; null for a leaf and a "show more".
  final bool? open;

  /// For a "show more": how many of the container at [path] still hide.
  final int hidden;

  const JsonLine({
    required this.key,
    required this.value,
    required this.path,
    required this.depth,
    this.open,
    this.hidden = 0,
  });
}

/// Children are listed a page at a time: a list of thousands would list
/// thousands of lines at once.
const jsonPage = 200;

/// The lines a tree of [data] shows: [isOpen] says which containers are
/// open, [shown] how many children each lists (a page unless set, raised
/// to reach [current], the search match on show).
List<JsonLine> jsonLines(
  Object? data, {
  required bool Function(String path, int depth) isOpen,
  required Map<String, int> shown,
  String? current,
}) {
  final lines = <JsonLine>[];
  void walk(Object? key, Object? value, String path, int depth) {
    final container = value is Map || value is List;
    final open = container && isOpen(path, depth);
    lines.add(
      JsonLine(
        key: key,
        value: value,
        path: path,
        depth: depth,
        open: container ? open : null,
      ),
    );
    if (!open) return;
    final length = value is Map ? value.length : (value as List).length;
    var listed = shown[path] ?? jsonPage;
    final at = _childOnPath(path, value, current);
    if (at != null && at >= listed) {
      listed = shown[path] = (at ~/ jsonPage + 1) * jsonPage;
    }
    final Iterable<(Object?, Object?)> entries = value is Map
        ? value.entries.map((e) => (e.key, e.value))
        : (value as List).indexed;
    for (final (k, v) in entries.take(listed)) {
      walk(k, v, jsonChildPath(path, k), depth + 1);
    }
    if (length > listed) {
      lines.add(
        JsonLine(
          key: null,
          value: null,
          path: path,
          depth: depth + 1,
          hidden: length - listed,
        ),
      );
    }
  }

  walk(null, data, '', 0);
  return lines;
}

/// Index of the child of the container [value] at [own] that [path] is in
/// or under.
int? _childOnPath(String own, Object? value, String? path) {
  if (path == null || path.length <= own.length || !path.startsWith(own)) {
    return null;
  }
  if (value is List) {
    final index = RegExp(r'^\[(\d+)\]').firstMatch(path.substring(own.length));
    return index == null ? null : int.parse(index.group(1)!);
  }
  if (value is! Map) return null;
  var i = 0;
  for (final key in value.keys) {
    final child = jsonChildPath(own, key);
    if (path == child ||
        path.startsWith('$child.') ||
        path.startsWith('$child[')) {
      return i;
    }
    i++;
  }
  return null;
}

/// A [JsonLine] drawn: a row, or the "show more" after a container's
/// children.
class JsonTreeRow extends StatelessWidget {
  final JsonLine line;

  /// The search, lowercased.
  final String query;

  /// Whether this is the current search match.
  final bool current;
  final VoidCallback onToggle;
  final VoidCallback onMore;

  const JsonTreeRow({
    super.key,
    required this.line,
    required this.query,
    required this.current,
    required this.onToggle,
    required this.onMore,
  });

  /// A string value longer than this shows only its start.
  static const _maxChars = 2000;

  @override
  Widget build(BuildContext context) {
    if (line.hidden > 0) {
      return _ShowMore(
        indent: line.depth * 16.0 + 16,
        count: line.hidden < jsonPage ? line.hidden : jsonPage,
        remaining: line.hidden,
        onTap: onMore,
      );
    }
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final value = line.value;
    final container = value is Map || value is List;
    final cut = value is String && value.length > _maxChars
        ? value.substring(0, _maxChars)
        : null;
    final (String text, Color color) = switch (value) {
      Map() => ('{${value.length}}', ColorTokens.mutedText(context)),
      List() => ('[${value.length}]', ColorTokens.mutedText(context)),
      String() => (
        cut == null ? '"$value"' : '"$cut…"',
        isDark ? const Color(0xFF98C379) : const Color(0xFF50A14F),
      ),
      num() => (
        '$value',
        isDark ? const Color(0xFFD19A66) : const Color(0xFF986801),
      ),
      bool() => (
        '$value',
        isDark ? const Color(0xFF56B6C2) : const Color(0xFF0184BC),
      ),
      _ => ('null', Colors.grey),
    };
    return _JsonRow(
      indent: line.depth * 16.0,
      expanded: line.open,
      onToggle: onToggle,
      keyText: line.key?.toString(),
      valueText: text,
      valueColor: color,
      valueSamples: value is String
          ? _colorSamples(cut ?? value, line.key)
          : const [],
      note: cut == null
          ? null
          : S.of(context).jsonLongValue((value as String).length),
      // Containers only match on their key.
      query: query,
      valueSearchable: !container,
      current: current,
      path: line.path,
      copyValue: () => _copyValue(value),
      isDark: isDark,
    );
  }

  /// Where [value]'s colors get a sample in its quoted text: before the
  /// quotes when all of it is one color.
  static List<(int, Color)> _colorSamples(String value, Object? key) {
    final found = findColors(value, key: key?.toString());
    final whole =
        found.length == 1 &&
        found.single.end - found.single.start == value.trim().length;
    return [for (final c in found) (whole ? 0 : c.start + 1, c.color)];
  }

  static String _copyValue(Object? value) {
    if (value is String) return value;
    if (value is! Map && value is! List) return '$value';
    try {
      return const JsonEncoder.withIndent('  ').convert(value);
    } catch (_) {
      return '$value';
    }
  }
}

/// One tree line: chevron (containers), key, value, search highlights, and
/// copy-key / copy-value / copy-path buttons on hover.
class _JsonRow extends StatefulWidget {
  final double indent;

  /// Null for a leaf.
  final bool? expanded;
  final VoidCallback onToggle;
  final String? keyText;
  final String valueText;
  final Color valueColor;

  /// Color samples to show in [valueText], at these offsets.
  final List<(int, Color)> valueSamples;

  /// Muted text after the value, such as how long a cut one really is.
  final String? note;
  final String query;
  final bool valueSearchable;
  final bool current;
  final String path;
  final String Function() copyValue;
  final bool isDark;

  const _JsonRow({
    required this.indent,
    required this.expanded,
    required this.onToggle,
    required this.keyText,
    required this.valueText,
    required this.valueColor,
    required this.valueSamples,
    this.note,
    required this.query,
    required this.valueSearchable,
    required this.current,
    required this.path,
    required this.copyValue,
    required this.isDark,
  });

  @override
  State<_JsonRow> createState() => _JsonRowState();
}

class _JsonRowState extends State<_JsonRow> {
  bool _hovered = false;

  /// [text] with every occurrence of the query marked.
  InlineSpan _marked(String text, TextStyle style) =>
      markQuery(text, widget.query, style, current: widget.current);

  void _copy(String text, String label) {
    Clipboard.setData(ClipboardData(text: text));
    showCopiedToast(context, label: label);
  }

  @override
  Widget build(BuildContext context) {
    final loc = S.of(context);
    final isDark = widget.isDark;
    final keyStyle = chromeMono(
      context,
      size: 12,
      color: isDark ? const Color(0xFFE06C75) : ColorTokens.primary,
      weight: FontWeight.w400,
    );
    final valueStyle = chromeMono(
      context,
      size: widget.expanded == null ? 12 : 11,
      color: widget.valueColor,
      weight: FontWeight.w400,
    );
    final keyText = widget.keyText;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Padding(
        padding: EdgeInsets.only(left: widget.indent, top: 1, bottom: 1),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Only the chevron toggles expand. Excluded from the ambient
            // SelectionArea so the arrow isn't dragged into copied text.
            SelectionContainer.disabled(
              child: widget.expanded == null
                  ? const SizedBox(width: 16)
                  : Semantics(button: true, label: widget.expanded! ? S.of(context).collapse : S.of(context).expand, child: GestureDetector(
                      onTap: widget.onToggle,
                      behavior: HitTestBehavior.opaque,
                      child: MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: Icon(
                          widget.expanded!
                              ? Icons.keyboard_arrow_down
                              : Icons.keyboard_arrow_right,
                          size: 16,
                          color: Colors.grey,
                        ),
                      ),
                    )),
            ),
            Flexible(
              child: Text.rich(
                TextSpan(
                  children: [
                    if (keyText != null) ...[
                      _marked(keyText, keyStyle),
                      TextSpan(text: ': ', style: keyStyle),
                    ],
                    widget.valueSearchable
                        ? TextSpan(
                            children: withColorSamples(
                              widget.valueText,
                              widget.valueSamples,
                              (piece) => _marked(piece, valueStyle),
                            ),
                          )
                        : TextSpan(text: widget.valueText, style: valueStyle),
                    if (widget.note case final note?)
                      TextSpan(
                        text: '  $note',
                        style: valueStyle.copyWith(color: Colors.grey),
                      ),
                  ],
                ),
              ),
            ),
            SelectionContainer.disabled(
              child: !_hovered
                  ? SizedBox(
                      width:
                          6 +
                          _RowAction.width *
                              ((keyText != null ? 1 : 0) +
                                  1 +
                                  (widget.path.isNotEmpty ? 1 : 0)),
                    )
                  : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(width: 6),
                    if (keyText != null)
                      _RowAction(
                        icon: LucideIcons.key,
                        tooltip: loc.jsonCopyKey,
                        onTap: () => _copy(keyText, loc.jsonKeyCopied),
                      ),
                    _RowAction(
                      icon: LucideIcons.copy,
                      tooltip: loc.jsonCopyValue,
                      onTap: () =>
                          _copy(widget.copyValue(), loc.jsonValueCopied),
                    ),
                    if (widget.path.isNotEmpty)
                      _RowAction(
                        icon: LucideIcons.route,
                        tooltip: '${loc.jsonCopyPath}: ${widget.path}',
                        onTap: () => _copy(widget.path, loc.jsonPathCopied),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The line after a container's shown children: shows [count] more.
class _ShowMore extends StatelessWidget {
  final double indent;
  final int count;
  final int remaining;
  final VoidCallback onTap;

  const _ShowMore({
    required this.indent,
    required this.count,
    required this.remaining,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return SelectionContainer.disabled(
      child: Padding(
        padding: EdgeInsets.only(left: indent, top: 2, bottom: 2),
        child: GestureDetector(
          onTap: onTap,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: Text(
              S.of(context).jsonShowMore(count, remaining),
              style: chromeMono(
                context,
                size: 11,
                color: ColorTokens.primary,
                weight: FontWeight.w400,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RowAction extends StatelessWidget {
  /// How wide one is: rows keep the room for theirs, so a value doesn't
  /// wrap differently when they show.
  static const width = 18.0;

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _RowAction({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(4),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
          child: Icon(icon, size: 12, color: ColorTokens.mutedText(context)),
        ),
      ),
    );
  }
}

/// [style] for a search match, stronger for the [current] one.
TextStyle queryMarkStyle(TextStyle style, {bool current = false}) =>
    style.copyWith(
      color: current ? const Color(0xFF1F2328) : null,
      backgroundColor: current
          ? const Color(0xFFFBBF24)
          : const Color(0x59FBBF24),
    );

/// [text] with every occurrence of the lowercased [query] marked, strongly
/// for the [current] search match.
InlineSpan markQuery(
  String text,
  String query,
  TextStyle style, {
  bool current = false,
}) {
  if (query.isEmpty) return TextSpan(text: text, style: style);
  final mark = queryMarkStyle(style, current: current);
  final spans = <TextSpan>[];
  final lower = text.toLowerCase();
  var start = 0;
  for (
    var i = lower.indexOf(query);
    i >= 0;
    i = lower.indexOf(query, i + query.length)
  ) {
    if (i > start) spans.add(TextSpan(text: text.substring(start, i)));
    spans.add(TextSpan(text: text.substring(i, i + query.length), style: mark));
    start = i + query.length;
  }
  if (start < text.length) spans.add(TextSpan(text: text.substring(start)));
  return TextSpan(style: style, children: spans);
}
