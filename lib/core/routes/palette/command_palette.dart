import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../l10n/generated/app_localizations.dart';
import '../../theme/chrome_palette.dart';
import 'fuzzy_score.dart';
import 'palette_items.dart';

/// Opens the command palette over the page at [path]; what it picks runs
/// with [context] (the shell's) once the palette has closed.
Future<void> showCommandPalette(
  BuildContext context,
  WidgetRef ref,
  String path,
) async {
  final loc = S.of(context);
  final picked = await showDialog<PaletteItem>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.25),
    builder: (_) => CommandPalette(items: paletteItems(ref, path, loc)),
  );
  if (picked != null && context.mounted) picked.run(context);
}

/// The ⌘K palette: a search box over pages, actions and recent events;
/// ↑/↓ pick, Enter or a click runs, Esc closes.
class CommandPalette extends StatefulWidget {
  final List<PaletteItem> items;

  const CommandPalette({super.key, required this.items});

  @override
  State<CommandPalette> createState() => _CommandPaletteState();
}

class _CommandPaletteState extends State<CommandPalette> {
  static const _rowHeight = 44.0;
  final _query = TextEditingController();
  final _scroll = ScrollController();
  late List<PaletteItem> _shown = _match('');
  int _at = 0;

  @override
  void dispose() {
    _query.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// Pages and actions for an empty query; else every match, best first.
  List<PaletteItem> _match(String query) {
    if (query.trim().isEmpty) {
      return [
        for (final item in widget.items)
          if (item.isCommand) item,
      ];
    }
    final scored = [
      for (final (i, item) in widget.items.indexed)
        if (fuzzyScore(query, item.title) case final score?) (score, i, item),
    ]..sort((a, b) => a.$1 != b.$1 ? b.$1 - a.$1 : a.$2 - b.$2);
    return [for (final (_, _, item) in scored.take(60)) item];
  }

  void _move(int by) {
    if (_shown.isEmpty) return;
    setState(() => _at = (_at + by) % _shown.length);
    if (!_scroll.hasClients) return;
    final top = _at * _rowHeight;
    final view = _scroll.position.viewportDimension;
    if (top < _scroll.offset) {
      _scroll.jumpTo(top);
    } else if (top + _rowHeight > _scroll.offset + view) {
      _scroll.jumpTo(top + _rowHeight - view);
    }
  }

  void _run(PaletteItem item) => Navigator.of(context).pop(item);

  @override
  Widget build(BuildContext context) {
    final p = ChromePalette.of(context);
    return Align(
      alignment: const Alignment(0, -0.6),
      child: Material(
        color: p.surface,
        elevation: 12,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600, maxHeight: 460),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                      _move(1),
                  const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                      _move(-1),
                  const SingleActivator(LogicalKeyboardKey.enter): () {
                    if (_shown.isNotEmpty) _run(_shown[_at]);
                  },
                },
                child: TextField(
                  controller: _query,
                  autofocus: true,
                  style: TextStyle(fontSize: 14, color: p.text),
                  decoration: InputDecoration(
                    hintText: S.of(context).paletteSearchHint,
                    hintStyle: TextStyle(fontSize: 14, color: p.textMuted),
                    prefixIcon: Icon(
                      LucideIcons.search,
                      size: 16,
                      color: p.textMuted,
                    ),
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(vertical: 16),
                  ),
                  onChanged: (q) => setState(() {
                    _shown = _match(q);
                    _at = 0;
                    if (_scroll.hasClients) _scroll.jumpTo(0);
                  }),
                ),
              ),
              Divider(height: 1, color: p.border),
              Flexible(
                child: _shown.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text(
                          S.of(context).paletteNoMatch,
                          style: TextStyle(fontSize: 13, color: p.textMuted),
                        ),
                      )
                    : ListView.builder(
                        controller: _scroll,
                        shrinkWrap: true,
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        itemExtent: _rowHeight,
                        itemCount: _shown.length,
                        itemBuilder: (context, i) => _Row(
                          item: _shown[i],
                          highlighted: i == _at,
                          onHover: () => setState(() => _at = i),
                          onTap: () => _run(_shown[i]),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  final PaletteItem item;
  final bool highlighted;
  final VoidCallback onHover;
  final VoidCallback onTap;

  const _Row({
    required this.item,
    required this.highlighted,
    required this.onHover,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = ChromePalette.of(context);
    final detail = item.detail;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => onHover(),
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 6),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: highlighted ? p.selected : null,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              Icon(item.icon, size: 15, color: p.textMuted),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: p.text),
                ),
              ),
              const SizedBox(width: 12),
              if (detail != null) ...[
                Text(
                  detail,
                  style: chromeMono(context, size: 11, color: p.textMuted),
                ),
                const SizedBox(width: 10),
              ],
              Text(
                item.kind,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: p.textMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
