import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/chrome_palette.dart';
import '../../../../core/theme/color_tokens.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../../models/disconnected_session.dart';
import 'count_chip.dart';

class SessionTile extends StatelessWidget {
  final DisconnectedSession session;
  final bool isSelected;
  final VoidCallback onTap;
  final VoidCallback onExport;
  final VoidCallback onRemove;

  const SessionTile({
    super.key,
    required this.session,
    required this.isSelected,
    required this.onTap,
    required this.onExport,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final d = session.deviceInfo;
    final time = _when(session.savedAt);
    final platColor = _platformColor(d.platform);

    return GestureDetector(
      onTap: onTap,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 100),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: isSelected
                ? ColorTokens.selectedBg(
                    Theme.of(context).brightness == Brightness.dark,
                  )
                : null,
            border: Border(
              bottom: BorderSide(
                color: theme.dividerColor.withValues(alpha: 0.3),
                width: 0.5,
              ),
              left: BorderSide(
                color: isSelected ? ColorTokens.selectedAccent : platColor,
                width: isSelected ? 3 : 2,
              ),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  // Platform badge
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: platColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      _platformLabel(d.platform),
                      style: TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
                        color: platColor,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      d.appName,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: isDark ? Colors.white : Colors.black87,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  _TileAction(
                    icon: LucideIcons.fileDown,
                    tooltip: S.of(context).historyExportSession,
                    onTap: onExport,
                  ),
                  const SizedBox(width: 8),
                  _TileAction(
                    icon: LucideIcons.x,
                    tooltip: S.of(context).historyRemoveSession,
                    onTap: onRemove,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Icon(LucideIcons.clock, size: 10, color: ColorTokens.mutedText(context)),
                  const SizedBox(width: 4),
                  Flexible(
                    flex: 2,
                    child: Text(
                      '${_originLabel(S.of(context), session.origin)} $time',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 10, color: ColorTokens.mutedText(context)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      d.deviceName != d.osVersion
                          ? '${d.deviceName} · ${d.osVersion}'
                          : d.osVersion,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: chromeMono(
                        context,
                        size: 9,
                        color: ColorTokens.mutedText(context),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              // Event counts
              Row(
                children: [
                  CountChip(
                    LucideIcons.terminal,
                    session.logs.length,
                    ColorTokens.logInfo,
                  ),
                  const SizedBox(width: 6),
                  CountChip(
                    LucideIcons.globe,
                    session.networkEntries.length,
                    ColorTokens.success,
                  ),
                  const SizedBox(width: 6),
                  CountChip(
                    LucideIcons.layers,
                    session.stateChanges.length,
                    ColorTokens.secondary,
                  ),
                  const SizedBox(width: 6),
                  CountChip(
                    LucideIcons.database,
                    session.storageEntries.length,
                    ColorTokens.warning,
                  ),
                  if (session.errors.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    CountChip(
                      LucideIcons.bug,
                      session.errors.length,
                      ColorTokens.error,
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _originLabel(S loc, SessionOrigin origin) => switch (origin) {
  SessionOrigin.disconnect => loc.historyOriginDisconnected,
  SessionOrigin.reload => loc.historyOriginReload,
  SessionOrigin.imported => loc.historyOriginImported,
};

/// The time alone for today, with the day before that.
String _when(DateTime t) {
  final now = DateTime.now();
  final today = t.year == now.year && t.month == now.month && t.day == now.day;
  return DateFormat(today ? 'HH:mm:ss' : 'MMM d, HH:mm').format(t);
}

class _TileAction extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _TileAction({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        child: GestureDetector(
          onTap: onTap,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: Icon(icon, size: 12, color: ColorTokens.mutedText(context)),
          ),
        ),
      ),
    );
  }
}

Color _platformColor(String platform) {
  switch (platform.toLowerCase()) {
    case 'flutter':
      return const Color(0xFF02569B);
    case 'react_native':
    case 'reactnative':
      return const Color(0xFF61DAFB);
    case 'android':
      return const Color(0xFF3DDC84);
    case 'ios':
      return const Color(0xFFF05138);
    default:
      return Colors.grey;
  }
}

String _platformLabel(String platform) {
  switch (platform.toLowerCase()) {
    case 'flutter':
      return 'FLUTTER';
    case 'react_native':
    case 'reactnative':
      return 'RN';
    case 'android':
      return 'ANDROID';
    case 'ios':
      return 'iOS';
    default:
      return platform.toUpperCase();
  }
}
