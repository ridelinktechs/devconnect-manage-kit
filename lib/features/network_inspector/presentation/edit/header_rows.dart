import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/chrome_palette.dart';
import '../../../../l10n/generated/app_localizations.dart';

/// Headers being edited, one pair of text fields per header.
class HeaderRows {
  final List<({TextEditingController name, TextEditingController value})> rows;

  HeaderRows(Map<String, String> headers)
    : rows = [
        for (final MapEntry(:key, :value) in headers.entries)
          (
            name: TextEditingController(text: key),
            value: TextEditingController(text: value),
          ),
      ];

  /// The headers as typed; rows without a name are left out.
  Map<String, String> get value => {
    for (final r in rows)
      if (r.name.text.trim().isNotEmpty) r.name.text.trim(): r.value.text,
  };

  void add() =>
      rows.add((name: TextEditingController(), value: TextEditingController()));

  void removeAt(int i) {
    final r = rows.removeAt(i);
    r.name.dispose();
    r.value.dispose();
  }

  void dispose() {
    for (final r in rows) {
      r.name.dispose();
      r.value.dispose();
    }
  }
}

/// [body] as text to edit: JSON indented, nothing as empty.
String editableBody(Object? body) => switch (body) {
  null => '',
  final String s => s,
  final other => const JsonEncoder.withIndent('  ').convert(other),
};

/// [headers] as name / value fields with a remove button each, and a way
/// to add one; [onChanged] runs after a header is typed, added or removed.
class HeaderRowsEditor extends StatelessWidget {
  final HeaderRows headers;
  final VoidCallback onChanged;

  const HeaderRowsEditor({
    super.key,
    required this.headers,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final p = ChromePalette.of(context);
    final mono = chromeMono(context, size: 12, color: p.text);
    InputDecoration box(String hint) => InputDecoration(
      hintText: hint,
      isDense: true,
      border: const OutlineInputBorder(),
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (i, row) in headers.rows.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              children: [
                SizedBox(
                  width: 200,
                  child: TextField(
                    controller: row.name,
                    style: mono,
                    decoration: box(S.of(context).networkHeaderHint),
                    onChanged: (_) => onChanged(),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: TextField(
                    controller: row.value,
                    style: mono,
                    decoration: box(S.of(context).value),
                    onChanged: (_) => onChanged(),
                  ),
                ),
                IconButton(
                  tooltip: S.of(context).networkRemoveHeader,
                  icon: const Icon(LucideIcons.x, size: 14),
                  onPressed: () {
                    headers.removeAt(i);
                    onChanged();
                  },
                ),
              ],
            ),
          ),
        TextButton.icon(
          onPressed: () {
            headers.add();
            onChanged();
          },
          icon: const Icon(LucideIcons.plus, size: 14),
          label: Text(S.of(context).networkAddHeader),
        ),
      ],
    );
  }
}
