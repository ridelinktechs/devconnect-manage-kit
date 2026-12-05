import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../components/inputs/focusable_tap.dart';
import '../../../../components/labels/device_source.dart';
import '../../../../core/preferences/stored_style.dart';
import '../../../../core/theme/chrome_palette.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../../models/log/error_event.dart';
import '../../../../server/providers/server_providers.dart';
import '../../../mock_server/presentation/shared/mock_look.dart';
import '../shared/error_tokens.dart';

final _time = DateFormat('HH:mm:ss.SSS');
const _tabular = [FontFeature.tabularFigures()];

/// Width of the severity and platform column that leads a card.
const _column = 84.0;

/// Which layout the Error Inspector's rows use: 0 cards led by a column of
/// severity and platform, 1 cards led by a severity tile, 2 one-line rows.
final errorRowStyleProvider = NotifierProvider<ErrorRowStyle, int>(
  ErrorRowStyle.new,
);

/// The layout picked for the Error Inspector's rows; see
/// [errorRowStyleProvider].
class ErrorRowStyle extends StoredStyle {
  @override
  String get key => 'errorRowStyle';

  @override
  int get count => 3;
}

/// How tall an error row is in [style], the gap to the next one included.
double errorRowExtent(int style) => switch (style) {
  1 => 70,
  2 => 30,
  _ => 76,
};

/// One error in the Error Inspector's list, laid out as
/// [errorRowStyleProvider] says: the severity in its color with its glyph,
/// the platform, the message, the first frame of its stack and the time.
/// Fatal errors and crashes sit on a faint wash of their color.
class ErrorListItem extends ConsumerStatefulWidget {
  final ErrorEvent entry;
  final bool isSelected;
  final VoidCallback onTap;
  final VoidCallback onCopy;

  const ErrorListItem({
    super.key,
    required this.entry,
    required this.isSelected,
    required this.onTap,
    required this.onCopy,
  });

  @override
  ConsumerState<ErrorListItem> createState() => _ErrorListItemState();
}

class _ErrorListItemState extends ConsumerState<ErrorListItem> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final style = ref.watch(errorRowStyleProvider);
    final p = ChromePalette.of(context);
    final isDark = p.isDark;
    final loc = S.of(context);
    final entry = widget.entry;
    final selected = widget.isSelected;
    final severity = entry.severity;
    final tint = severityColor(severity);
    final ink = severityInk(severity, isDark: isDark);
    final accent = mockAccent(isDark);
    final loud =
        severity == ErrorSeverity.fatal || severity == ErrorSeverity.crash;
    final word = errorSeverityLabel(loc, severity);
    final platform = platformLabel(loc, entry.platform);
    final platformGlyph = platformIcon(entry.platform);
    final platformTint = platformInk(entry.platform, isDark: isDark);
    final device = ref.watch(namesSourceProvider)
        ? ref.watch(
            connectedDevicesProvider.select(
              (devices) =>
                  devices.where((d) => d.deviceId == entry.deviceId).firstOrNull,
            ),
          )
        : null;
    final from = device == null
        ? null
        : DeviceSource(
            platform: device.platform,
            source: '${device.appName} · ${device.deviceName}',
          );
    final base = DefaultTextStyle.of(context).style.copyWith(height: 1.35);
    final muted = base.copyWith(fontSize: 12, color: p.textMuted);

    TextStyle mono(double size, Color color) => chromeMono(
      context,
      size: size,
      color: color,
      weight: FontWeight.w500,
    ).copyWith(height: 1.35);

    final message = Text(
      entry.message,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: mono(style == 2 ? 12.5 : 13, p.text),
    );
    final stackLine = entry.stackTrace?.split('\n').first;
    final stack = stackLine == null
        ? null
        : Text(
            stackLine,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: mono(11.5, p.textMuted),
          );
    final time = Text(
      _time.format(DateTime.fromMillisecondsSinceEpoch(entry.timestamp)),
      style: muted.copyWith(fontSize: 11.5, fontFeatures: _tabular),
    );
    final copy = IconButton(
      icon: const Icon(LucideIcons.copy, size: 14),
      onPressed: widget.onCopy,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(),
      tooltip: loc.copy,
      color: p.textMuted,
    );

    Widget pill({
      required IconData icon,
      required Color iconColor,
      required String text,
      required Color textColor,
      required FontWeight weight,
      Color? fill,
    }) => Container(
      width: _column,
      height: 20,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(6),
        border: fill == null ? Border.all(color: p.border) : null,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 11.5, color: iconColor),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: base.copyWith(
                fontSize: 11,
                height: 1.0,
                fontWeight: weight,
                color: textColor,
              ),
            ),
          ),
        ],
      ),
    );

    final cards = Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            pill(
              icon: severityIcon(severity),
              iconColor: ink,
              text: word,
              textColor: ink,
              weight: FontWeight.w700,
              fill: tint.withValues(alpha: isDark ? 0.15 : 0.11),
            ),
            const SizedBox(width: 10),
            Expanded(child: message),
            const SizedBox(width: 8),
            copy,
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            pill(
              icon: platformGlyph,
              iconColor: platformTint,
              text: platform,
              textColor: p.textMuted,
              weight: FontWeight.w600,
            ),
            if (from != null) ...[
              const SizedBox(width: 10),
              Flexible(child: from),
            ],
            const SizedBox(width: 10),
            Expanded(child: stack ?? const SizedBox.shrink()),
            const SizedBox(width: 12),
            time,
          ],
        ),
      ],
    );

    final tiles = Row(
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: tint.withValues(alpha: isDark ? 0.16 : 0.12),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: tint.withValues(alpha: isDark ? 0.32 : 0.28),
            ),
          ),
          child: Icon(severityIcon(severity), size: 18, color: ink),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: word,
                            style: base.copyWith(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: ink,
                            ),
                          ),
                          const WidgetSpan(child: SizedBox(width: 8)),
                          WidgetSpan(
                            alignment: PlaceholderAlignment.middle,
                            child: Icon(
                              platformGlyph,
                              size: 12,
                              color: platformTint,
                            ),
                          ),
                          const WidgetSpan(child: SizedBox(width: 5)),
                          TextSpan(text: platform),
                          if (from != null) ...[
                            const WidgetSpan(child: SizedBox(width: 12)),
                            WidgetSpan(
                              alignment: PlaceholderAlignment.middle,
                              child: from,
                            ),
                          ],
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: muted,
                    ),
                  ),
                  const SizedBox(width: 12),
                  time,
                ],
              ),
              const SizedBox(height: 5),
              Row(
                children: [
                  Expanded(flex: 3, child: message),
                  if (stack != null) ...[
                    const SizedBox(width: 12),
                    Expanded(flex: 2, child: stack),
                  ],
                ],
              ),
            ],
          ),
        ),
        const SizedBox(width: 4),
        copy,
      ],
    );

    // Below 640px, as when the detail panel is open, the row drops the
    // stack's first frame so the message keeps its room.
    final line = LayoutBuilder(
      builder: (context, box) {
        final roomy = box.maxWidth >= 640;
        return Row(
          children: [
            SizedBox(width: 86, child: time),
            SizedBox(
              width: 96,
              child: Row(
                children: [
                  Icon(severityIcon(severity), size: 12, color: ink),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      word,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: base.copyWith(
                        fontSize: 11.5,
                        height: 1.0,
                        fontWeight: FontWeight.w700,
                        color: ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(
              width: 22,
              child: Tooltip(
                message: platform,
                child: Icon(platformGlyph, size: 12, color: platformTint),
              ),
            ),
            if (roomy && from != null)
              SizedBox(
                width: 172,
                child: Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: from,
                ),
              ),
            Expanded(flex: 3, child: message),
            if (roomy && stack != null) ...[
              const SizedBox(width: 12),
              Expanded(flex: 2, child: stack),
            ],
            const SizedBox(width: 6),
            copy,
          ],
        );
      },
    );

    Widget tile;
    if (style == 2) {
      var fill = loud
          ? tint.withValues(alpha: isDark ? 0.08 : 0.06)
          : Colors.transparent;
      if (_hover) fill = Color.alphaBlend(p.hover, fill);
      if (selected) {
        fill = Color.alphaBlend(
          accent.withValues(alpha: isDark ? 0.14 : 0.09),
          fill,
        );
      }
      tile = AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: selected
                ? accent.withValues(alpha: 0.7)
                : Colors.transparent,
          ),
        ),
        child: line,
      );
    } else {
      var fill = loud
          ? Color.alphaBlend(
              tint.withValues(alpha: isDark ? 0.05 : 0.035),
              p.surface,
            )
          : p.surface;
      if (_hover) fill = Color.alphaBlend(p.hover, fill);
      if (selected) {
        fill = Color.alphaBlend(
          accent.withValues(alpha: isDark ? 0.10 : 0.06),
          fill,
        );
      }
      tile = Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: style == 1
              ? const EdgeInsets.fromLTRB(9, 8, 12, 8)
              : const EdgeInsets.fromLTRB(12, 7, 12, 7),
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected
                  ? accent
                  : _hover
                  ? p.textMuted.withValues(alpha: 0.5)
                  : p.border,
            ),
          ),
          child: style == 1 ? tiles : cards,
        ),
      );
    }

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: FocusableTap(
        onTap: widget.onTap,
        radius: style == 2 ? 6 : 12,
        child: tile,
      ),
    );
  }
}
