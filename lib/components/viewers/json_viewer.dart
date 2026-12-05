import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/utils/files/save_file.dart';
import '../../core/utils/scroll/smooth_scroll_controller.dart';
import '../../core/utils/ui/toast_utils.dart';
import '../../l10n/generated/app_localizations.dart';
import 'json/json_mini_button.dart';
import 'json/json_search_field.dart';
import 'json/json_table.dart';
import 'json/json_tree.dart';
import 'json_paths.dart';

export 'json/code_viewer.dart';
export 'json/json_pretty_viewer.dart';
export 'json/lazy_views.dart';
export 'json/view_mode_switcher.dart';

/// JSON tree: expand / collapse all, search (⌘F; Enter / ⇧Enter step
/// through matches, which get revealed and highlighted), copy a row's key,
/// value or path on hover, and a table view for a list of objects (the
/// search filters its rows; it downloads as CSV).
class JsonViewer extends StatefulWidget {
  final dynamic data;
  final bool initiallyExpanded;

  const JsonViewer({
    super.key,
    required this.data,
    this.initiallyExpanded = true,
  });

  @override
  State<JsonViewer> createState() => _JsonViewerState();
}

class _JsonViewerState extends State<JsonViewer> {
  final _scrollController = SmoothScrollController();
  final _search = TextEditingController();
  final _searchFocus = FocusNode();

  /// Containers opened or closed by hand, by path; the rest follow
  /// [_expandAll], the last expand or collapse all (none: the root opens).
  final _open = <String, bool>{};
  bool? _expandAll;

  /// How many children a container lists, by path, once past a page.
  final _shown = <String, int>{};

  /// On the current search match's row, to scroll it into view.
  final _currentKey = GlobalKey();

  /// The lines last listed, and the search match last scrolled to.
  List<JsonLine> _lines = const [];
  String? _revealed;
  bool _table = false;
  ({List<String> matches, Set<String> ancestors}) _found = (
    matches: const [],
    ancestors: const {},
  );
  int _current = 0;

  @override
  void didUpdateWidget(JsonViewer old) {
    super.didUpdateWidget(old);
    if (!identical(old.data, widget.data) && _search.text.isNotEmpty) {
      _found = jsonSearch(widget.data, _search.text);
      _current = 0;
      for (final path in _found.ancestors) {
        _open[path] = true;
      }
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  String _formatAll() {
    try {
      return const JsonEncoder.withIndent('  ').convert(widget.data);
    } catch (_) {
      return widget.data?.toString() ?? 'null';
    }
  }

  void _setAll(bool expanded) => setState(() {
    _expandAll = expanded;
    _open.clear();
  });

  bool _isOpen(String path, int depth) =>
      _open[path] ?? _expandAll ?? (depth == 0 && widget.initiallyExpanded);

  void _onQuery(String query) {
    setState(() {
      _found = jsonSearch(widget.data, query);
      _current = 0;
      for (final path in _found.ancestors) {
        _open[path] = true;
      }
    });
    _reveal();
  }

  void _step(int delta) {
    final n = _found.matches.length;
    if (n == 0) return;
    setState(() => _current = ((_current + delta) % n + n) % n);
    _reveal();
  }

  /// Scrolls a new current search match into view once it's listed, near
  /// it first when its row isn't built yet.
  void _reveal() {
    final path = _found.matches.isEmpty ? null : _found.matches[_current];
    if (path == _revealed) return;
    _revealed = path;
    if (path == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final row = _currentKey.currentContext;
      if (row != null) {
        Scrollable.ensureVisible(
          row,
          alignment: 0.3,
          duration: const Duration(milliseconds: 150),
        );
        return;
      }
      final index = _lines.indexWhere((l) => l.hidden == 0 && l.path == path);
      if (index < 0 || !_scrollController.hasClients) return;
      final pos = _scrollController.position;
      final perLine =
          (pos.maxScrollExtent + pos.viewportDimension) / _lines.length;
      pos.jumpTo(
        (index * perLine - pos.viewportDimension * 0.3).clamp(
          0.0,
          pos.maxScrollExtent,
        ),
      );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final row = _currentKey.currentContext;
        if (mounted && row != null) {
          Scrollable.ensureVisible(row, alignment: 0.3);
        }
      });
    });
  }

  /// The tree's lines; only those in view are built, and a short tree, or
  /// one in a caller's scroll view, is as tall as its lines.
  Widget _tree(Object? data, List<String> matches) {
    final query = _search.text.trim().toLowerCase();
    final current = query.isEmpty || matches.isEmpty
        ? null
        : matches[_current];
    final lines = _lines = jsonLines(
      data,
      isOpen: _isOpen,
      shown: _shown,
      current: current,
    );
    return LayoutBuilder(
      builder: (context, constraints) => ListView.builder(
        controller: _scrollController,
        shrinkWrap: !constraints.hasBoundedHeight || lines.length <= 300,
        padding: EdgeInsets.zero,
        itemCount: lines.length,
        itemBuilder: (context, i) {
        final line = lines[i];
        final isCurrent = line.hidden == 0 && line.path == current;
        return JsonTreeRow(
          key: isCurrent ? _currentKey : ValueKey((line.path, line.hidden > 0)),
          line: line,
          query: query,
          current: isCurrent,
          onToggle: () =>
              setState(() => _open[line.path] = !(line.open ?? false)),
          onMore: () => setState(
            () => _shown[line.path] =
                (_shown[line.path] ?? jsonPage) + jsonPage,
          ),
        );
        },
      ),
    );
  }

  Future<void> _exportCsv(List rows, List<int> hits, List<String> columns) =>
      saveTextFile(
        context,
        suggestedName: exportFileName('table', 'csv'),
        typeLabel: 'CSV',
        extension: 'csv',
        // A byte-order mark first, so Excel reads the file as UTF-8.
        content:
            String.fromCharCode(0xFEFF) +
            jsonTableCsv([for (final i in hits) rows[i] as Map], columns),
      );

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    if (data == null) {
      return Text('null', style: Theme.of(context).textTheme.labelMedium);
    }
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final columns = jsonTableColumns(data);
    final table = _table && columns != null;
    final matches = _found.matches;
    final query = _search.text.trim();
    // Rows of the table the search keeps (all of them without one).
    final hits = table ? jsonTableFilter(data as List, query) : const <int>[];
    return CallbackShortcuts(
      bindings: {
        SingleActivator(
          LogicalKeyboardKey.keyF,
          meta: Platform.isMacOS,
          control: !Platform.isMacOS,
        ): () =>
            _searchFocus.requestFocus(),
      },
      child: Focus(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _JsonViewerToolbar(
              isDark: isDark,
              tableAvailable: columns != null,
              table: table,
              onTable: (v) => setState(() => _table = v),
              search: _search,
              searchFocus: _searchFocus,
              onQuery: _onQuery,
              matchCount: matches.length,
              current: _current,
              onStep: _step,
              tableCount: table && query.isNotEmpty
                  ? '${hits.length}/${(data as List).length}'
                  : null,
              onExportCsv: table
                  ? () => _exportCsv(data as List, hits, columns)
                  : null,
              onExpandAll: () => _setAll(true),
              onCollapseAll: () => _setAll(false),
              onCopyAll: () {
                Clipboard.setData(ClipboardData(text: _formatAll()));
                showCopiedToast(context, label: S.of(context).jsonTreeCopiedAsJson);
              },
            ),
            const SizedBox(height: 6),
            Flexible(
              child: table
                  ? JsonTable(
                      rows: data as List,
                      hits: hits,
                      columns: columns,
                      query: query.toLowerCase(),
                    )
                  : SelectionArea(child: _tree(data, matches)),
            ),
          ],
        ),
      ),
    );
  }
}

class _JsonViewerToolbar extends StatelessWidget {
  final bool isDark;
  final bool tableAvailable;
  final bool table;
  final ValueChanged<bool> onTable;
  final TextEditingController search;
  final FocusNode searchFocus;
  final ValueChanged<String> onQuery;
  final int matchCount;
  final int current;
  final ValueChanged<int> onStep;

  /// Table mode: `shown/total` rows while searching.
  final String? tableCount;
  final VoidCallback? onExportCsv;
  final VoidCallback onExpandAll;
  final VoidCallback onCollapseAll;
  final VoidCallback onCopyAll;

  const _JsonViewerToolbar({
    required this.isDark,
    required this.tableAvailable,
    required this.table,
    required this.onTable,
    required this.search,
    required this.searchFocus,
    required this.onQuery,
    required this.matchCount,
    required this.current,
    required this.onStep,
    required this.tableCount,
    required this.onExportCsv,
    required this.onExpandAll,
    required this.onCollapseAll,
    required this.onCopyAll,
  });

  @override
  Widget build(BuildContext context) {
    final loc = S.of(context);
    final muted = isDark ? Colors.grey[400]! : Colors.grey[600]!;
    final accent = isDark ? const Color(0xFF7FD4E4) : const Color(0xFF0451A5);
    Widget mode(
      String label,
      IconData icon,
      bool selected,
      VoidCallback onTap,
    ) => GestureDetector(
      onTap: onTap,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: selected
                ? (isDark
                      ? Colors.white.withValues(alpha: 0.08)
                      : Colors.black.withValues(alpha: 0.06))
                : null,
            borderRadius: BorderRadius.circular(4),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 12, color: selected ? accent : muted),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: selected ? accent : muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return Container(
      height: 32,
      padding: const EdgeInsets.only(left: 8, right: 6),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF252526) : const Color(0xFFF0F0F0),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.06)
              : Colors.black.withValues(alpha: 0.06),
        ),
      ),
      child: Row(
        children: [
          mode(
            loc.jsonTreeView,
            LucideIcons.listTree,
            !table,
            () => onTable(false),
          ),
          if (tableAvailable) ...[
            const SizedBox(width: 2),
            mode(
              loc.jsonTableView,
              LucideIcons.table2,
              table,
              () => onTable(true),
            ),
          ],
          const SizedBox(width: 8),
          JsonSearchField(
            search: search,
            searchFocus: searchFocus,
            onQuery: onQuery,
            matchCount: matchCount,
            current: current,
            onStep: onStep,
            summary: table ? tableCount ?? '' : null,
            isDark: isDark,
          ),
          if (!table) ...[
            JsonMiniButton(
              icon: LucideIcons.chevronsUpDown,
              tooltip: loc.jsonExpandAll,
              isDark: isDark,
              onTap: onExpandAll,
            ),
            JsonMiniButton(
              icon: LucideIcons.chevronsDownUp,
              tooltip: loc.jsonCollapseAll,
              isDark: isDark,
              onTap: onCollapseAll,
            ),
          ],
          if (onExportCsv != null)
            JsonMiniButton(
              icon: LucideIcons.download,
              tooltip: loc.jsonExportCsv,
              isDark: isDark,
              onTap: onExportCsv!,
            ),
          JsonMiniButton(
            icon: LucideIcons.copy,
            tooltip: S.of(context).jsonCopyTreeAsJson,
            isDark: isDark,
            onTap: onCopyAll,
          ),
        ],
      ),
    );
  }
}
