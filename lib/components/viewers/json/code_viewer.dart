import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/theme/chrome_palette.dart';
import '../../../core/theme/color_tokens.dart';
import '../../../core/utils/code/code_generator.dart';
import '../../../core/utils/code/code_highlighter.dart';
import '../../../core/utils/scroll/smooth_scroll_controller.dart';
import '../../../core/utils/ui/toast_utils.dart';
import '../../../l10n/generated/app_localizations.dart';
import 'json_mini_button.dart';
import 'json_search_field.dart';
import 'text_search.dart';

/// Generated code for a JSON value: its types and the code building it,
/// searched together (⌘F; Enter / ⇧Enter step through the matches).
class CodeViewer extends StatefulWidget {
  final GeneratedCode generated;
  final CodeLang lang;
  final String languageLabel;

  const CodeViewer({
    super.key,
    required this.generated,
    required this.lang,
    required this.languageLabel,
  });

  @override
  State<CodeViewer> createState() => _CodeViewerState();
}

class _CodeViewerState extends State<CodeViewer> {
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  final _scroll = SmoothScrollController();
  final _typesKey = GlobalKey();
  final _codeKey = GlobalKey();

  /// Search hits in the types, then in the code.
  List<(int, int)> _typeMatches = const [];
  List<(int, int)> _codeMatches = const [];
  int _current = 0;

  /// The types and the code as shown, see [_cut].
  late String _types = _cut(widget.generated.types ?? '');
  late String _code = _cut(widget.generated.code);

  int get _matchCount => _typeMatches.length + _codeMatches.length;

  /// Laying out text this long at once stalls the app for seconds (minutes
  /// for a few MB), so longer [code] shows up to the line end before it.
  static String _cut(String code) {
    const max = 60000;
    if (code.length <= max) return code;
    final end = code.lastIndexOf('\n', max);
    return code.substring(0, end > 0 ? end : max);
  }

  @override
  void didUpdateWidget(CodeViewer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.generated, widget.generated)) {
      _types = _cut(widget.generated.types ?? '');
      _code = _cut(widget.generated.code);
      _find();
    }
  }

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _find() {
    _typeMatches = findMatches(_types, _search.text);
    _codeMatches = findMatches(_code, _search.text);
    if (_current >= _matchCount) _current = 0;
  }

  void _onQuery(String query) {
    setState(() {
      _current = 0;
      _find();
    });
    _reveal();
  }

  void _step(int delta) {
    final n = _matchCount;
    if (n == 0) return;
    setState(() => _current = ((_current + delta) % n + n) % n);
    _reveal();
  }

  void _reveal() {
    if (_matchCount == 0) return;
    final types = _typeMatches.length;
    if (_current < types) {
      revealTextOffset(_typesKey, _typeMatches[_current].$1);
    } else {
      revealTextOffset(_codeKey, _codeMatches[_current - types].$1);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final generated = widget.generated;
    final hasTypes = generated.types != null && generated.types!.isNotEmpty;
    final types = _typeMatches.length;
    final panels = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (hasTypes) ...[
          _CodePanel(
            isDark: isDark,
            icon: LucideIcons.fileCode,
            title: S.of(context).jsonCodeTypes,
            subtitle: widget.languageLabel,
            code: generated.types!,
            shown: _types,
            lang: widget.lang,
            copyLabel: S.of(context).jsonTypeDefinitionCopied,
            textKey: _typesKey,
            matches: _typeMatches,
            current: _current,
          ),
          const SizedBox(height: 12),
        ],
        _CodePanel(
          isDark: isDark,
          icon: LucideIcons.code,
          title: S.of(context).code,
          subtitle: widget.languageLabel,
          code: generated.code,
          shown: _code,
          lang: widget.lang,
          copyLabel: S.of(context).jsonCodeCopied(widget.languageLabel),
          textKey: _codeKey,
          matches: _codeMatches,
          current: _current - types,
        ),
      ],
    );
    final searchBar = Container(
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
          JsonSearchField(
            search: _search,
            searchFocus: _searchFocus,
            onQuery: _onQuery,
            matchCount: _matchCount,
            current: _current,
            onStep: _step,
            isDark: isDark,
          ),
        ],
      ),
    );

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
        // With a bounded height the code scrolls under the search bar, which
        // stays put; inside a caller's scroll view both scroll together.
        child: LayoutBuilder(
          builder: (context, constraints) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              searchBar,
              const SizedBox(height: 6),
              if (constraints.hasBoundedHeight)
                Flexible(
                  child: SingleChildScrollView(
                    controller: _scroll,
                    child: panels,
                  ),
                )
              else
                panels,
            ],
          ),
        ),
      ),
    );
  }
}

class _CodePanel extends StatelessWidget {
  final bool isDark;
  final IconData icon;
  final String title;
  final String subtitle;
  final String code;

  /// The start of [code] that is shown, or all of it.
  final String shown;
  final CodeLang lang;
  final String copyLabel;
  final GlobalKey textKey;

  /// Search hits in [code], and which of them is current (if any).
  final List<(int, int)> matches;
  final int current;

  const _CodePanel({
    required this.isDark,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.code,
    required this.shown,
    required this.lang,
    required this.copyLabel,
    required this.textKey,
    required this.matches,
    required this.current,
  });

  @override
  Widget build(BuildContext context) {
    final lineCount = '\n'.allMatches(code).length + 1;
    final spans = markMatches(
      CodeHighlighter.highlight(shown, lang, isDark),
      matches,
      current,
    );

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E1E1E) : const Color(0xFFFAFAFA),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.08)
              : Colors.black.withValues(alpha: 0.08),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Toolbar
          Container(
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF252526) : const Color(0xFFF0F0F0),
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(8),
              ),
              border: Border(
                bottom: BorderSide(
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.06)
                      : Colors.black.withValues(alpha: 0.06),
                ),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  icon,
                  size: 12,
                  color: isDark
                      ? const Color(0xFF7FD4E4)
                      : const Color(0xFF0451A5),
                ),
                const SizedBox(width: 6),
                Text(
                  title,
                  style: chromeMono(
                    context,
                    size: 10,
                    color: isDark ? Colors.grey.shade300 : Colors.grey.shade700,
                    weight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '· $subtitle',
                  style: chromeMono(
                    context,
                    size: 10,
                    color: ColorTokens.mutedText(context),
                    weight: FontWeight.w400,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  S.of(context).jsonLineCount(lineCount),
                  style: chromeMono(
                    context,
                    size: 10,
                    color: ColorTokens.mutedText(context),
                    weight: FontWeight.w400,
                  ),
                ),
                const Spacer(),
                JsonMiniButton(
                  icon: LucideIcons.copy,
                  tooltip: S.of(context).copy,
                  isDark: isDark,
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: code));
                    showCopiedToast(context, label: copyLabel);
                  },
                ),
              ],
            ),
          ),
          // Content — syntax-highlighted, selectable
          Padding(
            padding: const EdgeInsets.all(12),
            child: SelectionArea(
              child: Text.rich(
                key: textKey,
                TextSpan(
                  style: chromeMono(
                    context,
                    size: 12,
                    color: ChromePalette.of(context).text,
                    weight: FontWeight.w400,
                  ).copyWith(height: 1.5),
                  children: spans,
                ),
              ),
            ),
          ),
          if (shown.length < code.length)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Text(
                S.of(context).jsonCodeCut(
                  '\n'.allMatches(shown).length + 1,
                  lineCount,
                ),
                style: TextStyle(
                  fontSize: 11,
                  color: ColorTokens.mutedText(context),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
