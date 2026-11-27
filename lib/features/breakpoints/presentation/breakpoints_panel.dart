import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../components/feedback/empty_state.dart';
import '../../../core/theme/chrome_palette.dart';
import '../../../models/network/breakpoint.dart';
import '../../../server/providers/server_providers.dart';
import '../../../server/ws_message_handler.dart';
import '../../network_inspector/presentation/shared/command_feedback.dart';
import '../provider/breakpoint_providers.dart';
import 'hits/breakpoint_hit_editor.dart';
import 'hits/breakpoint_hit_row.dart';
import 'rules/breakpoint_rules_section.dart';

/// The Network page's Breakpoints tab: the rules on the left over the
/// requests paused on any device, the picked (else the oldest) paused
/// request's editor on the right.
class BreakpointsPanel extends ConsumerWidget {
  const BreakpointsPanel({super.key});

  /// Sends [action] for [hit]; says so only when the app didn't confirm,
  /// since a resumed request leaves the list.
  Future<void> _resume(
    BuildContext context,
    WidgetRef ref,
    BreakpointHit hit,
    String action, {
    Map<String, dynamic>? request,
    Map<String, dynamic>? response,
  }) async {
    final result = await ref
        .read(breakpointHitsProvider.notifier)
        .resume(hit, action: action, request: request, response: response);
    if (!context.mounted || result.status == CommandStatus.acked) return;
    showCommandResult(context, result, done: 'Request let go');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ChromePalette.of(context);
    final hits = ref.watch(breakpointHitsProvider);
    final selectedId = ref.watch(selectedBreakpointHitIdProvider);
    final selected =
        hits.where((h) => h.hitId == selectedId).firstOrNull ??
        hits.firstOrNull;
    final devices = ref.watch(connectedDevicesProvider);
    String deviceName(String id) =>
        devices.where((d) => d.deviceId == id).firstOrNull?.deviceName ?? id;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: 440,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const BreakpointRulesSection(),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                child: Text(
                  'Paused requests',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              Expanded(
                child: hits.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Text(
                          'Requests a rule stops wait here until you let them '
                          'go, or the app does after a minute.',
                          style: TextStyle(fontSize: 12, color: p.textMuted),
                        ),
                      )
                    : ListView.separated(
                        itemCount: hits.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (_, i) => BreakpointHitRow(
                          hit: hits[i],
                          deviceName: deviceName(hits[i].deviceId),
                          selected: hits[i] == selected,
                          onTap: () => ref
                              .read(selectedBreakpointHitIdProvider.notifier)
                              .set(hits[i].hitId),
                        ),
                      ),
              ),
            ],
          ),
        ),
        const VerticalDivider(width: 1),
        Expanded(
          child: selected == null
              ? EmptyState(
                  icon: LucideIcons.octagonPause,
                  title: 'Nothing paused',
                  subtitle:
                      'A request a breakpoint rule stops opens here, to edit '
                      'before it goes on.',
                )
              : BreakpointHitEditor(
                  key: ValueKey('${selected.deviceId}/${selected.hitId}'),
                  hit: selected,
                  deviceName: deviceName(selected.deviceId),
                  onResume: (action, {request, response}) => _resume(
                    context,
                    ref,
                    selected,
                    action,
                    request: request,
                    response: response,
                  ),
                ),
        ),
      ],
    );
  }
}
