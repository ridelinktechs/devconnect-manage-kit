import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../components/misc/service_tag.dart';
import '../../../../core/preferences/stored_style.dart';
import '../../../../core/theme/chrome_palette.dart';
import '../../../../core/theme/color_tokens.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../../models/network/network_entry.dart';
import '../../../../server/providers/server_providers.dart';
import '../../../mock_server/presentation/shared/mock_look.dart';
import '../../../settings/presentation/shared/focus_ring.dart';
import '../../provider/network_control.dart';

final _time = DateFormat('HH:mm:ss.SSS');
const _tabular = [FontFeature.tabularFigures()];
const _methodWidth = 58.0;

/// A path segment that is an id: a number, a uuid or a long hex string.
final _id = RegExp(r'^(\d+|[0-9a-fA-F-]{16,}|[0-9a-fA-F]{8,})$');

/// Which layout the HTTP cards use on their left while one is picked:
/// 0 labels leading both lines, 1 a status tile, 2 the path as a title over
/// a row of labels.
final requestCardStyleProvider = NotifierProvider<RequestCardStyle, int>(
  RequestCardStyle.new,
);

/// The layout picked for the HTTP cards; see [requestCardStyleProvider].
class RequestCardStyle extends StoredStyle {
  @override
  String get key => 'networkRowStyle';

  @override
  int get count => 3;
}

/// One request in the Network list, as a bordered card: the method, the
/// path coloured like code, how it ended, where it went and through what on
/// the left, laid out as [requestCardStyleProvider] says; how long it took,
/// as a number and a bar, and when on the right. Selecting it outlines the
/// card in purple; right-clicking offers to replay the request.
class RequestCard extends ConsumerStatefulWidget {
  final NetworkEntry entry;
  final bool isSelected;
  final VoidCallback onTap;

  const RequestCard({
    super.key,
    required this.entry,
    required this.isSelected,
    required this.onTap,
  });

  @override
  ConsumerState<RequestCard> createState() => _RequestCardState();
}

class _RequestCardState extends ConsumerState<RequestCard> {
  bool _hover = false;

  Future<void> _menu(TapUpDetails details) async {
    final at = details.globalPosition;
    final replay = await showMenu<bool>(
      context: context,
      position: RelativeRect.fromLTRB(at.dx, at.dy, at.dx, at.dy),
      items: [
        PopupMenuItem(
          value: true,
          enabled: widget.entry.bodyReplayable,
          child: Text(S.of(context).networkReplay),
        ),
      ],
    );
    if (replay == true && mounted) {
      replayNetworkRequest(context, ref, widget.entry);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = ChromePalette.of(context);
    final isDark = p.isDark;
    final loc = S.of(context);
    final entry = widget.entry;
    final style = ref.watch(requestCardStyleProvider);
    final device = ref.watch(namesSourceProvider)
        ? ref
              .watch(connectedDevicesProvider)
              .where((d) => d.deviceId == entry.deviceId)
              .firstOrNull
        : null;
    final base = DefaultTextStyle.of(context).style.copyWith(height: 1.35);
    final muted = base.copyWith(fontSize: 12, color: p.textMuted);

    final uri = Uri.tryParse(entry.url);
    final path = uri?.path ?? entry.url;
    final action = path.isEmpty || path == '/' ? entry.serviceAction : null;
    final query = action == null ? uri?.query ?? '' : '';

    final code = entry.statusCode;
    final pending = !entry.isComplete;
    final failed = entry.isComplete && code <= 0;
    final danger = mockDanger(isDark);
    final amber = statusInk(300, isDark: isDark);
    final accent = mockAccent(isDark);
    final ms = entry.duration;
    final took = ms == null || ms < 300
        ? p.text
        : ms < 1000
        ? amber
        : danger;

    final ink = pending
        ? amber
        : failed
        ? danger
        : statusInk(code, isDark: isDark);
    final tint = pending ? ColorTokens.warning : statusTint(code);
    final reason = pending || failed ? '' : statusReason(code);
    final method = entry.method.toUpperCase();
    final methodTint = ColorTokens.httpMethodColor(method);
    final methodColor = methodInk(entry.method, isDark: isDark);
    final glyph = pending
        ? LucideIcons.hourglass
        : failed
        ? LucideIcons.unplug
        : code < 200
        ? LucideIcons.circleDot
        : code < 300
        ? LucideIcons.circleCheck
        : code < 400
        ? LucideIcons.circleArrowRight
        : code < 500
        ? LucideIcons.circleAlert
        : LucideIcons.circleX;

    TextStyle mono(double size, Color color, [FontWeight? weight]) =>
        chromeMono(
          context,
          size: size,
          color: color,
          weight: weight ?? FontWeight.w600,
        ).copyWith(height: 1.0);

    Widget pill({
      required Color tint,
      required List<Widget> children,
      bool outline = false,
      bool quiet = false,
      bool round = false,
      double? width,
    }) => Container(
      width: width,
      height: 20,
      padding: EdgeInsets.symmetric(horizontal: round ? 9 : 7),
      alignment: width == null ? null : Alignment.center,
      decoration: BoxDecoration(
        color: outline || quiet
            ? null
            : tint.withValues(alpha: isDark ? 0.15 : 0.11),
        borderRadius: BorderRadius.circular(round ? 10 : 6),
        border: outline || quiet
            ? Border.all(
                color: quiet
                    ? p.border
                    : tint.withValues(alpha: isDark ? 0.5 : 0.42),
              )
            : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: children,
      ),
    );

    Widget methodPill({bool round = false, double? width}) => pill(
      tint: methodTint,
      outline: round,
      round: round,
      width: width,
      children: [
        Flexible(
          child: Text(
            method,
            maxLines: 1,
            overflow: TextOverflow.clip,
            style: mono(10.5, methodColor, FontWeight.w700),
          ),
        ),
      ],
    );

    Widget statusPill({bool round = false}) => pill(
      tint: tint,
      outline: round,
      round: round,
      children: [
        Icon(glyph, size: 11.5, color: ink),
        if (!pending && !failed) ...[
          const SizedBox(width: 4),
          Text('$code', style: mono(10.5, ink, FontWeight.w700)),
          if (reason.isNotEmpty) ...[
            const SizedBox(width: 5),
            Text(
              reason,
              maxLines: 1,
              style: base.copyWith(
                fontSize: 11,
                height: 1.0,
                fontWeight: FontWeight.w500,
                color: ink,
              ),
            ),
          ],
        ],
      ],
    );

    final (platformIcon, brand) = device == null
        ? (null, null)
        : platformLook(device.platform, isDark: isDark);
    final via = NetworkVia.isKnown(entry.via)
        ? entry.via.toLowerCase()
        : switch (device?.platform) {
            null => null,
            'react_native' => 'RN',
            'flutter' => 'Flutter',
            'android' => 'Android',
            'ios' => 'iOS',
            final other => other,
          };
    final viaPill = via == null
        ? null
        : pill(
            tint: p.textMuted,
            quiet: true,
            round: style == 2,
            children: [
              if (platformIcon != null) ...[
                Icon(platformIcon, size: 11.5, color: brand),
                const SizedBox(width: 5),
              ],
              Text(via, style: mono(10.5, p.textMuted)),
            ],
          );
    final service = entry.serviceName;
    final source = switch (entry.source) {
      'library' => loc.networkSourceLibrary,
      'system' => loc.networkSourceSystem,
      _ => null,
    };

    final keyInk = isDark ? const Color(0xFF9CDCFE) : const Color(0xFF0451A5);
    final valueInk = isDark ? const Color(0xFFCE9178) : const Color(0xFFA31515);
    final idInk = isDark ? const Color(0xFFD19A66) : const Color(0xFF986801);
    final punct = TextStyle(
      fontWeight: FontWeight.w400,
      color: p.textMuted.withValues(alpha: 0.8),
    );
    final pathSpans = <InlineSpan>[
      if (action != null)
        TextSpan(text: action)
      else if (path.isEmpty)
        const TextSpan(text: '/')
      else
        for (final (i, part) in path.split('/').indexed) ...[
          if (i > 0) TextSpan(text: '/', style: punct),
          if (part.isNotEmpty)
            TextSpan(
              text: part,
              style: _id.hasMatch(part) ? TextStyle(color: idInk) : null,
            ),
        ],
      if (query.isNotEmpty) ...[
        TextSpan(text: '?', style: punct),
        for (final (i, pair) in query.split('&').indexed) ...[
          if (i > 0) TextSpan(text: '&', style: punct),
          ...switch (pair.indexOf('=')) {
            -1 => [
              TextSpan(
                text: pair,
                style: TextStyle(color: keyInk),
              ),
            ],
            final at => [
              TextSpan(
                text: pair.substring(0, at),
                style: TextStyle(color: keyInk),
              ),
              TextSpan(text: '=', style: punct),
              TextSpan(
                text: pair.substring(at + 1),
                style: TextStyle(color: valueInk),
              ),
            ],
          },
        ],
      ],
    ];

    const gap = WidgetSpan(child: SizedBox(width: 10));
    const tight = WidgetSpan(child: SizedBox(width: 6));
    WidgetSpan span(Widget child) =>
        WidgetSpan(alignment: PlaceholderAlignment.middle, child: child);

    final line1 = Text.rich(
      TextSpan(
        children: [
          if (style == 0) ...[span(methodPill(width: _methodWidth)), gap],
          if (style == 1) ...[
            TextSpan(
              text: method,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: methodColor,
              ),
            ),
            const WidgetSpan(child: SizedBox(width: 9)),
          ],
          ...pathSpans,
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: mono(
        style == 2 ? 13.5 : 13,
        p.text,
        style == 2 ? FontWeight.w600 : FontWeight.w500,
      ).copyWith(height: 1.35),
    );

    final line2 = Text.rich(
      TextSpan(
        children: [
          if (style == 0) ...[span(statusPill()), gap],
          if (style == 2) ...[
            span(methodPill(round: true)),
            tight,
            span(statusPill(round: true)),
            if (viaPill != null) ...[tight, span(viaPill)],
            gap,
          ],
          if (failed && entry.error != null) ...[
            TextSpan(
              text: entry.error,
              style: TextStyle(color: danger),
            ),
            gap,
          ] else if (style == 1 && reason.isNotEmpty) ...[
            TextSpan(
              text: reason,
              style: TextStyle(color: code >= 300 ? ink : null),
            ),
            gap,
          ],
          TextSpan(text: uri?.host ?? ''),
          if (style != 2 && viaPill != null) ...[gap, span(viaPill)],
          if (service != null) ...[
            tight,
            span(
              pill(
                tint: ServiceTag.colorForService(service),
                round: style == 2,
                children: [
                  Text(
                    service,
                    style: base.copyWith(
                      fontSize: 11,
                      height: 1.0,
                      fontWeight: FontWeight.w600,
                      color: ServiceTag.colorForService(service),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (source != null) ...[
            tight,
            span(
              pill(
                tint: p.textMuted,
                quiet: true,
                round: style == 2,
                children: [
                  Text(
                    source,
                    style: base.copyWith(
                      fontSize: 11,
                      height: 1.0,
                      color: p.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (device != null) ...[
            gap,
            TextSpan(text: '${device.appName} · ${device.deviceName}'),
          ],
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: muted,
    );

    Widget details(bool bar) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Expanded(child: line1),
            if (ms != null) ...[
              const SizedBox(width: 12),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (bar) ...[
                    _TimeBar(ms: ms, color: ms < 300 ? p.textMuted : took),
                    const SizedBox(width: 10),
                  ],
                  SizedBox(
                    width: 56,
                    child: Text(
                      formatDelay(ms),
                      textAlign: TextAlign.right,
                      style: base.copyWith(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        fontFeatures: _tabular,
                        color: took,
                      ),
                    ),
                  ),
                ],
              ),
            ] else if (pending) ...[
              const SizedBox(width: 12),
              Text(
                loc.protocolStatusPending,
                style: base.copyWith(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: amber,
                ),
              ),
            ],
          ],
        ),
        SizedBox(height: style == 2 ? 7 : 6),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            if (style == 0) const SizedBox(width: _methodWidth + 10),
            Expanded(child: line2),
            const SizedBox(width: 12),
            Text(
              _time.format(
                DateTime.fromMillisecondsSinceEpoch(entry.startTime),
              ),
              style: muted.copyWith(fontSize: 11.5, fontFeatures: _tabular),
            ),
          ],
        ),
      ],
    );

    final tile = Container(
      width: 46,
      height: 46,
      decoration: BoxDecoration(
        color: tint.withValues(alpha: isDark ? 0.16 : 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: tint.withValues(alpha: isDark ? 0.32 : 0.28)),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(glyph, size: pending || failed ? 18 : 15, color: ink),
          if (!pending && !failed) ...[
            const SizedBox(height: 4),
            Text('$code', style: mono(12, ink, FontWeight.w800)),
          ],
        ],
      ),
    );

    var fill = p.surface;
    if (_hover) fill = Color.alphaBlend(p.hover, fill);
    if (widget.isSelected) {
      fill = Color.alphaBlend(
        accent.withValues(alpha: isDark ? 0.10 : 0.06),
        fill,
      );
    }
    final edge = widget.isSelected
        ? accent
        : _hover
        ? p.textMuted.withValues(alpha: 0.5)
        : p.border;

    return GestureDetector(
      onSecondaryTapUp: _menu,
      child: FocusRing(
        onTap: widget.onTap,
        radius: 12,
        selected: widget.isSelected,
        label: '$method ${action ?? path}',
        onHover: (v) => setState(() => _hover = v),
        child: LayoutBuilder(
          builder: (context, box) => AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: EdgeInsets.fromLTRB(style == 1 ? 10 : 14, 10, 12, 10),
            decoration: BoxDecoration(
              color: fill,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: edge),
            ),
            child: style == 1
                ? Row(
                    children: [
                      Tooltip(
                        message: pending
                            ? loc.protocolStatusPending
                            : failed
                            ? loc.paletteNetworkFailed
                            : '$code $reason'.trim(),
                        child: tile,
                      ),
                      const SizedBox(width: 12),
                      Expanded(child: details(box.maxWidth >= 438)),
                    ],
                  )
                : details(box.maxWidth >= 438),
          ),
        ),
      ),
    );
  }
}

/// How long a request took, as a bar on a log scale from 1 ms (a sliver) to
/// 10 s (full width), so the slow requests stand out down the list.
class _TimeBar extends StatelessWidget {
  final int ms;
  final Color color;

  const _TimeBar({required this.ms, required this.color});

  @override
  Widget build(BuildContext context) {
    final p = ChromePalette.of(context);
    final share = (math.log(ms + 1) / math.log(10001)).clamp(0.06, 1.0);
    return Container(
      width: 64,
      height: 4,
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(
        color: p.border.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(2),
      ),
      child: FractionallySizedBox(
        widthFactor: share,
        heightFactor: 1,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      ),
    );
  }
}
