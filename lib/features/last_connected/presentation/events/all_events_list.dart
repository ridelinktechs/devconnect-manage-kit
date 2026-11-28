import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../components/feedback/empty_state.dart';
import '../../../../core/theme/color_tokens.dart';
import '../../../../core/utils/format/duration_format.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../../models/disconnected_session.dart';
import '../../../../models/log/log_entry.dart';
import 'event_row.dart';
import 'timeline_event.dart';

class AllEventsList extends StatelessWidget {
  final DisconnectedSession session;

  /// Only the performance samples, which the other events leave out: they
  /// come every second or so.
  final bool performance;
  final ScrollController? controller;

  const AllEventsList({
    super.key,
    required this.session,
    this.performance = false,
    this.controller,
  });

  @override
  Widget build(BuildContext context) {
    final events = (performance ? _performanceEvents() : _events(S.of(context)))
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));

    if (events.isEmpty) {
      return EmptyState(
        icon: LucideIcons.inbox,
        title: S.of(context).noEventsYet,
      );
    }

    return ListView.builder(
      controller: controller,
      itemCount: events.length,
      itemBuilder: (context, index) => EventRow(event: events[index]),
    );
  }

  List<TimelineEvent> _performanceEvents() => [
    for (final p in session.performance)
      TimelineEvent(
        timestamp: p.timestamp,
        type: 'PERF',
        color: ColorTokens.info,
        icon: LucideIcons.activity,
        title: p.label ?? p.metricType.name,
        subtitle: p.value.toStringAsFixed(1),
      ),
  ];

  List<TimelineEvent> _events(S loc) => [
    for (final l in session.logs)
      TimelineEvent(
        timestamp: l.timestamp,
        type: 'LOG',
        color: _logColor(l.level),
        icon: LucideIcons.terminal,
        title: l.message,
        subtitle: l.level.name.toUpperCase(),
      ),
    for (final n in session.networkEntries)
      TimelineEvent(
        timestamp: n.startTime,
        type: 'API',
        color: ColorTokens.success,
        icon: LucideIcons.globe,
        title: '${n.method} ${n.url}',
        subtitle: n.isComplete ? '${n.statusCode}' : loc.inProgress,
      ),
    for (final s in session.stateChanges)
      TimelineEvent(
        timestamp: s.timestamp,
        type: 'STATE',
        color: ColorTokens.secondary,
        icon: LucideIcons.layers,
        title: s.actionName,
        subtitle: s.stateManagerType,
      ),
    for (final s in session.storageEntries)
      TimelineEvent(
        timestamp: s.timestamp,
        type: 'STORE',
        color: ColorTokens.warning,
        icon: LucideIcons.database,
        title: s.key,
        subtitle: s.operation,
      ),
    for (final e in session.errors)
      TimelineEvent(
        timestamp: e.timestamp,
        type: 'ERROR',
        color: ColorTokens.error,
        icon: LucideIcons.bug,
        title: e.message,
        subtitle: e.severity.name.toUpperCase(),
      ),
    for (final d in session.display)
      TimelineEvent(
        timestamp: d.timestamp,
        type: 'DISP',
        color: ColorTokens.accent,
        icon: LucideIcons.monitor,
        title: d.name,
        subtitle: d.preview ?? '',
      ),
    for (final a in session.asyncOps)
      TimelineEvent(
        timestamp: a.timestamp,
        type: 'ASYNC',
        color: ColorTokens.primaryLight,
        icon: LucideIcons.timer,
        title: a.description,
        subtitle: a.status.name,
      ),
    for (final b in session.benchmarks)
      TimelineEvent(
        timestamp: b.startTime,
        type: 'BENCH',
        color: ColorTokens.secondary,
        icon: LucideIcons.gauge,
        title: b.title,
        subtitle: b.duration == null ? '' : formatDuration(b.duration!),
      ),
    for (final l in session.leaks)
      TimelineEvent(
        timestamp: l.timestamp,
        type: 'LEAK',
        color: ColorTokens.warning,
        icon: LucideIcons.droplet,
        title: l.objectName,
        subtitle: l.severity.name,
      ),
    for (final g in session.graphql)
      TimelineEvent(
        timestamp: g.timestamp,
        type: 'GQL',
        color: ColorTokens.accent,
        icon: LucideIcons.braces,
        title: '${g.type} ${g.operation}',
        subtitle: g.error ?? (g.isComplete ? loc.historyStatusDone : loc.inProgress),
      ),
    for (final w in session.websocket)
      TimelineEvent(
        timestamp: w.timestamp,
        type: 'WS',
        color: ColorTokens.secondary,
        icon: LucideIcons.arrowLeftRight,
        title: w.payload.isEmpty ? w.url : w.payload,
        subtitle: w.direction,
      ),
    for (final c in session.grpc)
      TimelineEvent(
        timestamp: c.timestamp,
        type: 'GRPC',
        color: ColorTokens.primary,
        icon: LucideIcons.network,
        title: '${c.service}/${c.method}',
        subtitle: c.status ?? loc.inProgress,
      ),
    for (final m in session.mockAudit)
      TimelineEvent(
        timestamp: m.timestamp,
        type: 'MOCK',
        color: ColorTokens.success,
        icon: LucideIcons.server,
        title: '${m.method} ${m.url}',
        subtitle: '${m.statusCode}',
      ),
  ];

  Color _logColor(LogLevel level) {
    switch (level) {
      case LogLevel.debug:
        return ColorTokens.logDebug;
      case LogLevel.info:
        return ColorTokens.logInfo;
      case LogLevel.warn:
        return ColorTokens.logWarn;
      case LogLevel.error:
        return ColorTokens.logError;
    }
  }
}
