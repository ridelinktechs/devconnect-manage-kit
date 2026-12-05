import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/routes/page_hooks.dart';
import '../../core/theme/color_tokens.dart';
import '../../l10n/generated/app_localizations.dart';

/// The search box of a page's toolbar; ⌘F focuses the page's first one.
class SearchField extends StatefulWidget {
  final String? hintText;
  final ValueChanged<String> onChanged;
  final VoidCallback? onClear;
  final TextEditingController? controller;

  const SearchField({
    super.key,
    this.hintText,
    required this.onChanged,
    this.onClear,
    this.controller,
  });

  @override
  State<SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<SearchField> {
  final _focus = FocusNode(debugLabel: 'SearchField');
  String? _path;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_path != null) return;
    _path = PagePath.of(context);
    if (_path case final path?) {
      (PageHooks.searchFields[path] ??= []).add(_focus);
    }
  }

  @override
  void dispose() {
    if (_path case final path?) {
      final fields = PageHooks.searchFields[path];
      fields?.remove(_focus);
      if (fields != null && fields.isEmpty) PageHooks.searchFields.remove(path);
    }
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return SizedBox(
      height: 32,
      child: TextField(
        controller: widget.controller,
        focusNode: _focus,
        onChanged: widget.onChanged,
        style: TextStyle(
          fontSize: 13,
          color: isDark ? Colors.white : Colors.black87,
        ),
        decoration: InputDecoration(
          hintText: widget.hintText ?? S.of(context).searchHint,
          hintStyle: TextStyle(
            fontSize: 13,
            color: ColorTokens.mutedText(context),
          ),
          prefixIcon: Icon(
            LucideIcons.search,
            size: 14,
            color: ColorTokens.mutedText(context),
          ),
          prefixIconConstraints: const BoxConstraints(minWidth: 36),
          suffixIcon: widget.onClear != null
              ? Tooltip(message: S.of(context).clear, child: GestureDetector(
                  onTap: widget.onClear,
                  child: Icon(
                    LucideIcons.x,
                    size: 14,
                    color: ColorTokens.mutedText(context),
                  ),
                ))
              : null,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12),
          filled: true,
          fillColor: isDark
              ? const Color(0xFF21262D)
              : const Color(0xFFEEF0F2),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide.none,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide(
              color: theme.colorScheme.primary.withValues(alpha: 0.5),
              width: 1,
            ),
          ),
        ),
      ),
    );
  }
}
