// Lucian UX/UI Prompt #072 · MIT License (c) 2026 Seokwoooo · https://lucianlabs.dev/uxui-prompt/#072
// Lucian UX/UI Prompt #227 · MIT License (c) 2026 Seokwoooo · https://lucianlabs.dev/uxui-prompt/#227
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../components/inputs/focusable_tap.dart';
import '../../../../components/labels/device_source.dart';
import '../../../../core/preferences/stored_style.dart';
import '../../../../core/theme/chrome_palette.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../../models/storage/storage_entry.dart';
import '../../../../server/providers/server_providers.dart';
import '../../../mock_server/presentation/shared/mock_look.dart';
import '../shared/storage_preview.dart';
import '../shared/storage_tokens.dart';

final _time = DateFormat('HH:mm:ss.SSS');
const _tabular = [FontFeature.tabularFigures()];

/// Width of the operation and platform column that leads a card.
const _column = 84.0;

/// Which layout the history's rows use: 0 cards led by a column of
/// operation and platform, 1 cards led by an operation tile, 2 one-line
/// rows.
final storageRowStyleProvider = NotifierProvider<StorageRowStyle, int>(
  StorageRowStyle.new,
);

/// The layout picked for the history's rows; see [storageRowStyleProvider].
class StorageRowStyle extends StoredStyle {
  @override
  String get key => 'storageRowStyle';

  @override
  int get count => 3;
}

/// How tall a history row is in [style], the gap to the next one included.
double storageRowExtent(int style) => switch (style) {
  1 => 70,
  2 => 30,
  _ => 90,
};

/// One storage operation in the history, laid out as
/// [storageRowStyleProvider] says: the operation in its color with its
/// glyph, the key, the value and its shape, then the store, the app and
/// device and the time, quieter. A delete sits on a faint wash of its
/// color, and one that just arrived glows for a moment like the new orders
/// of Lucian #227.
class StorageEntryTile extends ConsumerStatefulWidget {
  final StorageEntry entry;
  final bool isSelected;
  final VoidCallback onTap;

  /// Whether the operation just arrived, so it glows.
  final bool fresh;

  const StorageEntryTile({
    super.key,
    required this.entry,
    required this.isSelected,
    required this.onTap,
    this.fresh = false,
  });

  @override
  ConsumerState<StorageEntryTile> createState() => _StorageEntryTileState();
}

class _StorageEntryTileState extends ConsumerState<StorageEntryTile> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final style = ref.watch(storageRowStyleProvider);
    final loc = S.of(context);
    final p = ChromePalette.of(context);
    final isDark = p.isDark;
    final entry = widget.entry;
    final selected = widget.isSelected;
    final device = ref.watch(namesSourceProvider)
        ? ref.watch(
            connectedDevicesProvider.select(
              (devices) =>
                  devices.where((d) => d.deviceId == entry.deviceId).firstOrNull,
            ),
          )
        : null;
    final op = entry.operation.toLowerCase();
    final word = op.isEmpty ? op : '${op[0].toUpperCase()}${op.substring(1)}';
    final opColor = storageOpColor(op);
    final opInk = storageInk(opColor, isDark);
    final store = storageLabel(loc, entry.storageType, entry.storeId);
    final storeInk = storageInk(storageTypeColor(entry.storageType), isDark);
    final accent = mockAccent(isDark);
    final gone = entry.value == null && (op == 'delete' || op == 'clear');
    final loud = op == 'delete' || op == 'clear';
    final base = DefaultTextStyle.of(context).style.copyWith(height: 1.35);
    final muted = base.copyWith(fontSize: 12, color: p.textMuted);

    TextStyle mono(
      double size,
      Color color, [
      FontWeight weight = FontWeight.w500,
    ]) => chromeMono(
      context,
      size: size,
      color: color,
      weight: weight,
    ).copyWith(height: 1.35);

    final (platformIcon, platformTint) = device == null
        ? (null, null)
        : platformLook(device.platform, isDark: isDark);
    final platformName = switch (device?.platform) {
      null => null,
      'react_native' => 'RN',
      'flutter' => 'Flutter',
      'android' => 'Android',
      'ios' => 'iOS',
      final other => other,
    };
    final source = device == null
        ? null
        : '${device.appName} · ${device.deviceName}';

    final key = Text(
      entry.key.isEmpty ? loc.storageNoKey : entry.key,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: mono(
        13,
        entry.key.isEmpty ? p.textMuted : p.text,
        FontWeight.w600,
      ),
    );
    final value = Text(
      gone ? '—' : storageValuePreview(entry.value),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: mono(style == 2 ? 12 : 12.5, p.textMuted),
    );
    final shape = entry.value == null
        ? null
        : Text(
            storageShapeOf(loc, entry.value),
            style: muted.copyWith(fontSize: 11.5, fontFeatures: _tabular),
          );
    final time = Text(
      _time.format(DateTime.fromMillisecondsSinceEpoch(entry.timestamp)),
      style: muted.copyWith(fontSize: 11.5, fontFeatures: _tabular),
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
              icon: storageOpIcon(op),
              iconColor: opInk,
              text: word,
              textColor: opInk,
              weight: FontWeight.w700,
              fill: opColor.withValues(alpha: isDark ? 0.15 : 0.11),
            ),
            const SizedBox(width: 10),
            Expanded(child: key),
            if (shape != null) ...[const SizedBox(width: 10), shape],
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            if (platformIcon != null)
              pill(
                icon: platformIcon,
                iconColor: platformTint!,
                text: platformName!,
                textColor: p.textMuted,
                weight: FontWeight.w600,
              )
            else
              const SizedBox(width: _column),
            const SizedBox(width: 10),
            Expanded(child: value),
          ],
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            const SizedBox(width: _column + 10),
            Flexible(
              child: Text(
                store,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: mono(11.5, storeInk, FontWeight.w600),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                source ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: muted,
              ),
            ),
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
            color: opColor.withValues(alpha: isDark ? 0.16 : 0.12),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: opColor.withValues(alpha: isDark ? 0.32 : 0.28),
            ),
          ),
          child: Icon(storageOpIcon(op), size: 18, color: opInk),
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
                              color: opInk,
                            ),
                          ),
                          TextSpan(
                            text: '   $store',
                            style: mono(12, storeInk, FontWeight.w600),
                          ),
                          if (platformIcon != null) ...[
                            const WidgetSpan(child: SizedBox(width: 10)),
                            WidgetSpan(
                              alignment: PlaceholderAlignment.middle,
                              child: Icon(
                                platformIcon,
                                size: 12,
                                color: platformTint,
                              ),
                            ),
                            const WidgetSpan(child: SizedBox(width: 5)),
                          ],
                          if (source != null) TextSpan(text: source),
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
                  Flexible(flex: 2, child: key),
                  const SizedBox(width: 12),
                  Expanded(flex: 3, child: value),
                  if (shape != null) ...[const SizedBox(width: 10), shape],
                ],
              ),
            ],
          ),
        ),
      ],
    );

    // Below 640px, as when the detail panel is open, the row drops the
    // store so the key and value keep their room.
    final line = LayoutBuilder(
      builder: (context, box) {
        final roomy = box.maxWidth >= 640;
        return Row(
          children: [
            SizedBox(width: 86, child: time),
            SizedBox(
              width: 84,
              child: Row(
                children: [
                  Icon(storageOpIcon(op), size: 12, color: opInk),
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
                        color: opInk,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(
              width: roomy && source != null ? 172 : 22,
              child: platformIcon == null
                  ? null
                  : roomy && source != null
                  ? Padding(
                      padding: const EdgeInsets.only(right: 12),
                      child: DeviceSource(
                        platform: device!.platform,
                        source: source,
                      ),
                    )
                  : Tooltip(
                      message: source ?? platformName!,
                      child: Icon(platformIcon, size: 12, color: platformTint),
                    ),
            ),
            SizedBox(width: 200, child: key),
            const SizedBox(width: 12),
            Expanded(child: value),
            if (roomy) ...[
              const SizedBox(width: 12),
              SizedBox(
                width: 150,
                child: Text(
                  store,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.end,
                  style: mono(11.5, storeInk),
                ),
              ),
            ],
          ],
        );
      },
    );

    Widget tile = TweenAnimationBuilder<double>(
      tween: Tween(begin: widget.fresh ? 1 : 0, end: 0),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 1400),
      curve: Curves.ease,
      child: switch (style) {
        1 => tiles,
        2 => line,
        _ => cards,
      },
      builder: (context, glow, child) {
        final wash = accent.withValues(alpha: 0.22 * glow);
        if (style == 2) {
          var fill = loud
              ? opColor.withValues(alpha: isDark ? 0.08 : 0.06)
              : Colors.transparent;
          if (_hover) fill = Color.alphaBlend(p.hover, fill);
          if (selected) {
            fill = Color.alphaBlend(
              accent.withValues(alpha: isDark ? 0.14 : 0.09),
              fill,
            );
          }
          return AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: Color.alphaBlend(wash, fill),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: selected
                    ? accent.withValues(alpha: 0.7)
                    : Colors.transparent,
              ),
            ),
            child: child,
          );
        }
        var fill = loud
            ? Color.alphaBlend(
                opColor.withValues(alpha: isDark ? 0.05 : 0.035),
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
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: style == 1
                ? const EdgeInsets.fromLTRB(9, 8, 12, 8)
                : const EdgeInsets.fromLTRB(12, 7, 12, 7),
            decoration: BoxDecoration(
              color: Color.alphaBlend(wash, fill),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: selected
                    ? accent
                    : _hover
                    ? p.textMuted.withValues(alpha: 0.5)
                    : p.border,
              ),
            ),
            child: child,
          ),
        );
      },
    );

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Semantics(
        button: true,
        selected: selected,
        label: '$word $store ${entry.key}',
        child: FocusableTap(
          onTap: widget.onTap,
          radius: style == 2 ? 6 : 12,
          child: tile,
        ),
      ),
    );
  }
}
