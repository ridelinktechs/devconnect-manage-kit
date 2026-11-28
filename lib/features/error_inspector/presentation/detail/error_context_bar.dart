import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/routes/reveal.dart';
import '../../../../core/theme/chrome_palette.dart';
import '../../../../core/utils/ui/toast_utils.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../../models/log/error_event.dart';
import '../../../console/provider/console_providers.dart';
import '../../../network_inspector/provider/network_providers.dart';
import '../../../state_inspector/provider/state_providers.dart';

/// Under an error's header: opens the request, state change or log its
/// device sent last at (or before) the error's time.
class ErrorContextBar extends ConsumerWidget {
  final ErrorEvent entry;

  const ErrorContextBar({super.key, required this.entry});

  /// Reveals the entry of [entries] nearest to the error on the page at
  /// [path], or says there is none from the device.
  void _jump<T>(
    BuildContext context,
    WidgetRef ref, {
    required String path,
    required String none,
    required List<T> entries,
    required String Function(T) idOf,
    required String Function(T) deviceOf,
    required int Function(T) timeOf,
  }) {
    final nearest = nearestAtOrBefore(
      entries,
      entry.timestamp,
      fromDevice: (e) => deviceOf(e) == entry.deviceId,
      timeOf: timeOf,
    );
    if (nearest == null) {
      showInfoToast(context, message: none);
      return;
    }
    revealEntry(
      context,
      ref,
      path: path,
      id: idOf(nearest),
      deviceId: entry.deviceId,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ChromePalette.of(context);
    Widget button(IconData icon, String label, VoidCallback onPressed) =>
        TextButton.icon(
          onPressed: onPressed,
          icon: Icon(icon, size: 13),
          label: Text(label, style: const TextStyle(fontSize: 11.5)),
          style: TextButton.styleFrom(
            foregroundColor: p.textMuted,
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 8),
          ),
        );
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: p.border)),
      ),
      child: Wrap(
        spacing: 2,
        children: [
          button(
            LucideIcons.globe,
            S.of(context).errorsContextNetwork,
            () => _jump(
              context,
              ref,
              path: '/network',
              none: S.of(context).errorsContextNoRequests,
              entries: ref.read(networkEntriesProvider),
              idOf: (e) => e.id,
              deviceOf: (e) => e.deviceId,
              timeOf: (e) => e.startTime,
            ),
          ),
          button(
            LucideIcons.layers,
            S.of(context).errorsContextState,
            () => _jump(
              context,
              ref,
              path: '/state',
              none: S.of(context).errorsContextNoState,
              entries: ref.read(stateChangesProvider),
              idOf: (e) => e.id,
              deviceOf: (e) => e.deviceId,
              timeOf: (e) => e.timestamp,
            ),
          ),
          button(
            LucideIcons.terminal,
            S.of(context).errorsContextLogs,
            () => _jump(
              context,
              ref,
              path: '/console',
              none: S.of(context).errorsContextNoLogs,
              entries: ref.read(consoleEntriesProvider),
              idOf: (e) => e.id,
              deviceOf: (e) => e.deviceId,
              timeOf: (e) => e.timestamp,
            ),
          ),
        ],
      ),
    );
  }
}
