import 'package:flutter/painting.dart';

import '../../../../models/state/state_change.dart';
import '../../../console/presentation/event_row/log_message_spans.dart';
import '../shared/diff_summary.dart';

/// Green, amber and red: what a change added, changed and removed, and an
/// action that succeeded, is waiting or failed.
typedef ChangeSigns = ({Color added, Color changed, Color removed});

/// What a library puts before the name it reports on: `@action `, `atom:`,
/// `CartViewModel: `; or the whole name, as in `@@INIT`.
final _lead = RegExp(r'^(?:@@?[\w$]+\s*|[\w$.-]+:\s*(?=\S))');

/// What a library puts after it: a lifecycle word or `(idle -> loading)`.
final _tail = RegExp(
  r'\s+(?:\([^()]*\)|changed|updated|added|removed|created|disposed|closed|'
  r'mounted|unmounted|initialized|started|stopped)$',
);

/// Whether [action] names [store] as a word of its own, as `AuthBloc
/// changed` names `AuthBloc`, so the row need not put the store before it.
bool namesStore(String action, String store) =>
    RegExp('(?<![\\w\$])${RegExp.escape(store)}(?![\\w\$])').hasMatch(action);

/// [action] as spans: the name it acts on in the text color, the library's
/// scaffolding around it (`@action`, `atom:`, ` updated`, slashes) in
/// [LogInk.punct], and a last `/fulfilled`, `/pending` or `/rejected` in
/// [signs]' green, amber or red. A name that is all scaffolding, such as
/// `@@INIT`, takes [LogInk.type].
List<TextSpan> actionSpans(String action, LogInk ink, ChangeSigns signs) {
  final lead = _lead.firstMatch(action)?.group(0) ?? '';
  if (lead.length == action.length) {
    return [
      TextSpan(
        text: action,
        style: TextStyle(color: ink.type),
      ),
    ];
  }
  final rest = action.substring(lead.length);
  final tail = _tail.firstMatch(rest)?.group(0) ?? '';
  final parts = rest.substring(0, rest.length - tail.length).split('/');
  final quiet = TextStyle(color: ink.punct);
  final outcome = parts.length < 2
      ? null
      : switch (parts.last.toLowerCase()) {
          'fulfilled' || 'success' || 'succeeded' || 'done' => signs.added,
          'pending' || 'loading' || 'request' => signs.changed,
          'rejected' || 'failure' || 'failed' || 'error' => signs.removed,
          _ => null,
        };
  return [
    if (lead.isNotEmpty) TextSpan(text: lead, style: quiet),
    for (final (i, part) in parts.indexed) ...[
      if (i > 0) TextSpan(text: '/', style: quiet),
      TextSpan(
        text: part,
        style: i == parts.length - 1 && outcome != null
            ? TextStyle(color: outcome)
            : null,
      ),
    ],
    if (tail.isNotEmpty) TextSpan(text: tail, style: quiet),
  ];
}

/// The first [max] entries of [diff] as spans: `+`, `~` or `−` in [signs]'
/// color, the path in [LogInk.key], then the value it got, lost, or went
/// from and to, colored by its type.
List<TextSpan> changeSpans(
  List<StateDiffEntry> diff,
  LogInk ink,
  ChangeSigns signs, {
  int max = 4,
}) {
  TextSpan value(dynamic v) => TextSpan(
    text: briefValue(v),
    style: TextStyle(
      color: switch (v) {
        String _ => ink.string,
        num _ => ink.number,
        Map _ || List _ => ink.punct,
        _ => ink.type,
      },
    ),
  );
  return [
    for (final (i, d) in diff.take(max).indexed) ...[
      if (i > 0) const TextSpan(text: '   '),
      TextSpan(
        text: switch (d.operation) {
          'add' => '+ ',
          'remove' => '− ',
          _ => '~ ',
        },
        style: TextStyle(
          color: switch (d.operation) {
            'add' => signs.added,
            'remove' => signs.removed,
            _ => signs.changed,
          },
          fontWeight: FontWeight.w700,
        ),
      ),
      TextSpan(
        text: d.path,
        style: TextStyle(color: ink.key),
      ),
      const TextSpan(text: '  '),
      ...switch (d.operation) {
        'add' => [value(d.newValue)],
        'remove' => [value(d.oldValue)],
        _ => [
          value(d.oldValue),
          TextSpan(
            text: ' → ',
            style: TextStyle(color: ink.punct),
          ),
          value(d.newValue),
        ],
      },
    ],
  ];
}
