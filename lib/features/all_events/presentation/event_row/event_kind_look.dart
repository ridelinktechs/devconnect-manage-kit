import 'package:flutter/material.dart';

import '../../../../core/theme/chrome_palette.dart';
import '../../../../core/theme/color_tokens.dart';
import '../../../../core/utils/format/duration_format.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../../models/display/display_entry.dart';
import '../../../../models/log/error_event.dart';
import '../../../../models/log/log_entry.dart';
import '../../../../models/network/network_entry.dart';
import '../../../../models/state/state_change.dart';
import '../../../../models/storage/storage_entry.dart';
import '../../../console/presentation/event_row/log_message_spans.dart';
import '../../../mock_server/presentation/shared/mock_look.dart';
import '../../../state_inspector/presentation/event_row/state_change_spans.dart';
import '../../../state_inspector/presentation/shared/diff_summary.dart';
import '../../../state_inspector/presentation/shared/manager_look.dart';
import '../../../storage_viewer/presentation/shared/storage_preview.dart';
import '../../../storage_viewer/presentation/shared/storage_tokens.dart';
import '../../provider/all_events_provider.dart';
import 'event_row.dart';

const _tabular = [FontFeature.tabularFigures()];

/// `write` as `Write`.
String _word(String s) =>
    s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';

/// How an event's kind shows in the All Events rows: its glyph, its color
/// as a tint and as text, and its name. A request takes the color of how it
/// went: amber while it runs, red when it failed. An error takes the color
/// of how bad it is: amber for a warning, blue for a note.
class EventKindLook {
  final IconData icon;
  final Color tint;
  final Color ink;
  final String name;

  const EventKindLook({
    required this.icon,
    required this.tint,
    required this.ink,
    required this.name,
  });

  factory EventKindLook.of(UnifiedEvent e, S loc, {required bool isDark}) {
    final info = EventRow.typeInfoFor(e);
    final tint = switch (e.rawData) {
      NetworkEntry(isComplete: false) => ColorTokens.warning,
      NetworkEntry(:final statusCode)
          when statusCode <= 0 || statusCode >= 400 =>
        ColorTokens.error,
      NetworkEntry() => ColorTokens.success,
      ErrorEvent(severity: ErrorSeverity.warning) => ColorTokens.warning,
      ErrorEvent(severity: ErrorSeverity.info) => ColorTokens.logInfo,
      _ => info.color,
    };
    return EventKindLook(
      icon: info.icon,
      tint: tint,
      ink: Color.lerp(
        tint,
        isDark ? Colors.white : Colors.black,
        isDark ? 0.25 : 0.35,
      )!,
      name: switch (e.type) {
        EventType.log => _word(e.level),
        EventType.network => loc.network,
        EventType.state => loc.state,
        EventType.storage => loc.storage,
        EventType.display => loc.displayTitle,
        EventType.asyncOp => loc.asyncTitle,
        EventType.error => loc.error,
      },
    );
  }
}

/// Green, amber and red for what a state change added, changed and removed.
ChangeSigns changeSignsOf(ChromePalette p) => (
  added: p.success,
  changed: p.isDark ? ColorTokens.warning : const Color(0xFF9A6700),
  removed: mockDanger(p.isDark),
);

/// [e]'s title as spans colored like code, the way its own page colors it:
/// a log's message as the Console does, a request's method, a state action
/// as the State Inspector does, a storage operation in its color, an error
/// in red, amber when it is a warning and plain when it is a note.
List<InlineSpan> eventTitleSpans(UnifiedEvent e, S loc, ChromePalette p) {
  final isDark = p.isDark;
  final ink = LogInk.of(
    isDark: isDark,
    muted: p.textMuted,
    error: mockDanger(isDark),
  );
  switch (e.rawData) {
    case LogEntry log:
      return logMessageSpans(log.message, ink).$1;
    case NetworkEntry req:
      final cut = e.title.indexOf(' ');
      if (cut > 0) {
        return [
          TextSpan(
            text: e.title.substring(0, cut),
            style: TextStyle(
              color: methodInk(req.method, isDark: isDark),
              fontWeight: FontWeight.w700,
            ),
          ),
          TextSpan(text: e.title.substring(cut)),
        ];
      }
    case StateChange sc:
      if (sc.actionName.isEmpty) {
        return [
          TextSpan(
            text: loc.stateNoActionName,
            style: TextStyle(color: p.textMuted),
          ),
        ];
      }
      return actionSpans(sc.actionName, ink, changeSignsOf(p));
    case StorageEntry st:
      final op = st.operation.toLowerCase();
      return [
        TextSpan(
          text: _word(op),
          style: TextStyle(color: storageInk(storageOpColor(op), isDark)),
        ),
        TextSpan(text: ' ${st.key}'),
      ];
    case ErrorEvent err:
      return [
        TextSpan(
          text: err.message.split('\n').first,
          style: switch (err.severity) {
            ErrorSeverity.info => null,
            ErrorSeverity.warning => TextStyle(color: changeSignsOf(p).changed),
            _ => TextStyle(color: mockDanger(isDark)),
          },
        ),
      ];
  }
  return [TextSpan(text: e.title)];
}

/// What else places [e] beside its title: a log's tag, a request's host, a
/// state change's library and store, a storage operation's store, an
/// error's source.
String eventContext(UnifiedEvent e, S loc) {
  switch (e.rawData) {
    case LogEntry log:
      return log.tag ?? '';
    case NetworkEntry req:
      return Uri.tryParse(req.url)?.host ?? '';
    case StateChange sc:
      final look = ManagerLook.of(sc.stateManagerType, loc);
      return look.store == null ? look.label : '${look.label} · ${look.store}';
    case StorageEntry st:
      return storageLabel(loc, st.storageType, st.storeId);
    case ErrorEvent err:
      return err.source ?? '';
  }
  return eventSubtitle(loc, e);
}

/// How [event] turned out, for the end of its row: a request's status and
/// how long it took, a log's level, an error's severity, what a state
/// change added, changed and removed, a stored value's shape.
class EventOutcome extends StatelessWidget {
  final UnifiedEvent event;
  final EventKindLook look;

  const EventOutcome({super.key, required this.event, required this.look});

  @override
  Widget build(BuildContext context) {
    final p = ChromePalette.of(context);
    final loc = S.of(context);
    final isDark = p.isDark;
    final muted = TextStyle(color: p.textMuted);
    final spans = <InlineSpan>[
      ...switch (event.rawData) {
        NetworkEntry(isComplete: false) => [
          TextSpan(
            text: loc.inProgress,
            style: TextStyle(color: look.ink),
          ),
        ],
        NetworkEntry(:final statusCode, :final duration) => [
          TextSpan(
            text: '$statusCode',
            style: chromeMono(
              context,
              size: 12,
              color: statusInk(statusCode, isDark: isDark),
              weight: FontWeight.w700,
            ),
          ),
          if (duration != null)
            TextSpan(text: '  ${formatDuration(duration)}', style: muted),
        ],
        LogEntry() || ErrorEvent() => [
          TextSpan(
            text: switch (event.rawData) {
              ErrorEvent err => _word(err.severity.name),
              _ => look.name,
            },
            style: TextStyle(color: look.ink),
          ),
        ],
        StateChange sc => _diffCounts(DiffSummary.of(sc.diff), p),
        StorageEntry(:final value) when value != null => [
          TextSpan(text: storageShapeOf(loc, value), style: muted),
        ],
        AsyncOperationEntry op => [
          TextSpan(
            text: _word(op.status.name),
            style: TextStyle(color: look.ink),
          ),
          if (op.duration != null)
            TextSpan(text: '  ${formatDuration(op.duration!)}', style: muted),
        ],
        _ => const <InlineSpan>[],
      },
    ];
    if (spans.isEmpty) return const SizedBox.shrink();
    return Text.rich(
      TextSpan(children: spans),
      maxLines: 1,
      style: DefaultTextStyle.of(context).style.copyWith(
        fontSize: 11.5,
        height: 1.0,
        fontWeight: FontWeight.w600,
        color: p.textMuted,
        fontFeatures: _tabular,
      ),
    );
  }

  static List<InlineSpan> _diffCounts(DiffSummary diff, ChromePalette p) {
    final signs = changeSignsOf(p);
    return [
      for (final (text, color) in [
        if (diff.added > 0) ('+${diff.added}', signs.added),
        if (diff.changed > 0) ('~${diff.changed}', signs.changed),
        if (diff.removed > 0) ('−${diff.removed}', signs.removed),
      ]) ...[
        TextSpan(
          text: '$text ',
          style: TextStyle(color: color),
        ),
      ],
    ];
  }
}
