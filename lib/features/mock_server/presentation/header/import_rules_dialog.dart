import 'package:flutter/material.dart';

/// Asks how [count] imported rules join the [existing] ones: true to
/// replace them all, false to merge, null when cancelled.
Future<bool?> askImportMode(
  BuildContext context, {
  required int count,
  required int existing,
}) => showDialog<bool>(
  context: context,
  builder: (context) => AlertDialog(
    title: Text('Import $count rule${count == 1 ? '' : 's'}'),
    content: Text(
      'You have $existing rule${existing == 1 ? '' : 's'} already. Merge '
      'keeps them, replacing only rules with the same id; Replace removes '
      'them first.',
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      TextButton(
        onPressed: () => Navigator.pop(context, true),
        child: const Text('Replace'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, false),
        child: const Text('Merge'),
      ),
    ],
  ),
);
