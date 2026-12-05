import 'package:flutter/material.dart';

import '../../../../l10n/generated/app_localizations.dart';

/// Asks how [count] imported rules join the [existing] ones: true to
/// replace them all, false to merge, null when cancelled.
Future<bool?> askImportMode(
  BuildContext context, {
  required int count,
  required int existing,
}) => showDialog<bool>(
  context: context,
  builder: (context) => AlertDialog(
    title: Text(S.of(context).mockImportTitle(count)),
    content: Text(
      S.of(context).mockImportBody(existing),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(S.of(context).cancel),
      ),
      TextButton(
        onPressed: () => Navigator.pop(context, true),
        child: Text(S.of(context).mockReplace),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, false),
        child: Text(S.of(context).mockMerge),
      ),
    ],
  ),
);
