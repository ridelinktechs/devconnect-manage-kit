// Lucian UX/UI Prompt #098 · MIT License (c) 2026 Seokwoooo · https://lucianlabs.dev/uxui-prompt/#098
// Lucian UX/UI Prompt #091 · MIT License (c) 2026 Seokwoooo · https://lucianlabs.dev/uxui-prompt/#091
// Lucian UX/UI Prompt #186 · MIT License (c) 2026 Seokwoooo · https://lucianlabs.dev/uxui-prompt/#186
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/color_tokens.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../mock_server/presentation/shared/mock_look.dart';

/// The server on the All Events header, as one bar split into parts: a
/// tile showing how the server is, the port, the devices on it, and an end
/// that stops and restarts the server, or starts it once it is down. While
/// the server listens the tile's broadcast tower sends out waves, and a
/// ring spreads from it each time a device joins; while the server starts a
/// plug reaches for the port. A taken port or a stopped server tints the
/// tile and its words with its color.
class ServerStatus extends StatelessWidget {
  final bool running;
  final bool portOccupied;
  final bool restarting;
  final int port;
  final int deviceCount;

  /// Why the server could not start, shown on hover while its port is taken.
  final String? startError;

  /// Whether to leave out the devices and the server's state, for a narrow
  /// header.
  final bool compact;
  final VoidCallback onRestart;
  final VoidCallback onStop;

  const ServerStatus({
    super.key,
    required this.running,
    required this.portOccupied,
    required this.restarting,
    required this.port,
    required this.deviceCount,
    required this.startError,
    required this.compact,
    required this.onRestart,
    required this.onStop,
  });

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? ColorTokens.lightBackground : ColorTokens.darkNeutral;
    final muted = ColorTokens.mutedText(context);
    final listening = running && !restarting && !portOccupied;
    final occupied = portOccupied && !restarting;
    final up = running || restarting;
    final green = isDark ? ColorTokens.success : const Color(0xFF1A7F37);
    final (IconData? glyph, Color tone) = restarting
        ? (
            LucideIcons.plug,
            isDark ? ColorTokens.primaryLight : ColorTokens.primary,
          )
        : occupied
        ? (
            LucideIcons.triangleAlert,
            isDark ? ColorTokens.warning : const Color(0xFF9A6700),
          )
        : !running
        ? (LucideIcons.unplug, mockDanger(isDark))
        : (null, green);
    final base = TextStyle(
      fontSize: 12.5,
      fontWeight: FontWeight.w500,
      color: occupied ? tone : muted,
    );
    final strong = base.copyWith(
      fontWeight: FontWeight.w600,
      color: occupied ? tone : ink,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    final Widget? detail = compact || occupied
        ? null
        : restarting
        ? Text(s.restarting, style: base)
        : !running
        ? Text(s.stopped, style: base.copyWith(color: tone))
        : deviceCount == 0
        ? Text(s.noDevicesConnected, style: base)
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _RollingCount(value: deviceCount, style: strong),
              Text(
                ' ${deviceCount == 1 ? s.eventsDeviceUnit : s.eventsDevicesUnit}',
                style: base,
              ),
            ],
          );

    Widget info = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _Beacon(
          glyph: glyph,
          connecting: restarting,
          tone: tone,
          tint: tone.withValues(alpha: isDark ? 0.16 : 0.12),
          devices: listening ? deviceCount : 0,
        ),
        const SizedBox(width: 8),
        Text.rich(
          TextSpan(
            style: base,
            children: _emphasized(
              occupied ? s.portOccupied(port) : s.eventsServerPort(port),
              '$port',
              strong,
            ),
          ),
        ),
        if (detail != null) ...[
          const SizedBox(width: 10),
          const _Rule(),
          const SizedBox(width: 10),
          detail,
        ],
        const SizedBox(width: 10),
      ],
    );
    final tip = occupied
        ? startError
        : listening
        ? s.listeningOnPort(port)
        : null;
    if (tip != null) info = Tooltip(message: tip, child: info);

    return Container(
      height: 30,
      padding: const EdgeInsets.only(left: 3),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(9),
        color: isDark
            ? Colors.white.withValues(alpha: 0.045)
            : Colors.black.withValues(alpha: 0.03),
        border: Border.all(color: ColorTokens.hairline(context)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          info,
          const _Rule(),
          if (up) ...[
            _EndButton(
              icon: LucideIcons.square,
              size: 11.5,
              tooltip: s.stop,
              hoverInk: mockDanger(isDark),
              onTap: restarting ? null : onStop,
            ),
            _EndButton(
              icon: LucideIcons.rotateCcw,
              tooltip: s.restartServer,
              last: true,
              onTap: restarting ? null : onRestart,
            ),
          ] else
            _EndButton(
              icon: LucideIcons.play,
              size: 12,
              tooltip: s.start,
              hoverInk: green,
              last: true,
              onTap: onRestart,
            ),
        ],
      ),
    );
  }

  /// [text] as spans, with [part] in [style] where it occurs.
  static List<TextSpan> _emphasized(String text, String part, TextStyle style) {
    final at = text.indexOf(part);
    if (at < 0) return [TextSpan(text: text)];
    return [
      TextSpan(text: text.substring(0, at)),
      TextSpan(text: part, style: style),
      TextSpan(text: text.substring(at + part.length)),
    ];
  }
}

/// A hairline between the bar's parts.
class _Rule extends StatelessWidget {
  const _Rule();

  @override
  Widget build(BuildContext context) =>
      Container(width: 1, height: 14, color: ColorTokens.hairline(context));
}

/// The bar's tile. While the server listens it shows the broadcast tower,
/// whose waves light up one after another, and a ring spreads from the tile
/// each time [devices] grows; otherwise it shows [glyph], which reaches up
/// as if plugging in while [connecting].
class _Beacon extends StatefulWidget {
  final IconData? glyph;
  final bool connecting;
  final Color tone;
  final Color tint;
  final int devices;

  const _Beacon({
    required this.glyph,
    required this.connecting,
    required this.tone,
    required this.tint,
    required this.devices,
  });

  @override
  State<_Beacon> createState() => _BeaconState();
}

class _BeaconState extends State<_Beacon> with TickerProviderStateMixin {
  late final _scan = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );
  late final _reach = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  );
  late final _ping = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 800),
  );
  bool _still = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    _sync();
  }

  @override
  void didUpdateWidget(_Beacon old) {
    super.didUpdateWidget(old);
    if (widget.devices > old.devices) _ping.forward(from: 0);
    _sync();
  }

  @override
  void dispose() {
    _scan.dispose();
    _reach.dispose();
    _ping.dispose();
    super.dispose();
  }

  /// Runs the tower's waves while it shows, and the plug's reach while the
  /// server starts.
  void _sync() {
    if (widget.glyph == null && !_still) {
      if (!_scan.isAnimating) _scan.repeat();
    } else if (_scan.isAnimating) {
      _scan.reset();
    }
    if (widget.connecting) {
      if (!_reach.isAnimating) _reach.repeat(reverse: true);
    } else if (_reach.isAnimating) {
      _reach.reset();
    }
  }

  @override
  Widget build(BuildContext context) {
    final glyph = widget.glyph;
    final tone = widget.tone;
    final Widget face;
    if (glyph == null) {
      face = RepaintBoundary(
        child: CustomPaint(
          painter: _TowerPainter(scan: _scan, color: tone, moving: !_still),
        ),
      );
    } else if (widget.connecting) {
      face = AnimatedBuilder(
        animation: _reach,
        builder: (context, _) {
          final t = Curves.easeInOut.transform(_reach.value);
          return Transform.translate(
            offset: Offset(0, _still ? 0 : 1.5 - 3 * t),
            child: Icon(
              glyph,
              size: 13,
              color: tone.withValues(alpha: tone.a * (0.5 + 0.5 * t)),
            ),
          );
        },
      );
    } else {
      face = Icon(glyph, size: 13, color: tone);
    }
    return CustomPaint(
      painter: _PingPainter(ping: _ping, color: tone, still: _still),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        width: 22,
        height: 22,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(6),
          color: widget.tint,
        ),
        child: face,
      ),
    );
  }
}

/// Lucide's radio tower, drawn so its waves can light up on their own: the
/// inner pair first, the outer pair a beat later.
class _TowerPainter extends CustomPainter {
  final AnimationController scan;
  final Color color;

  /// Whether the waves light up in turn; when not, they stay lit.
  final bool moving;

  _TowerPainter({required this.scan, required this.color, required this.moving})
    : super(repaint: scan);

  static final _mast = Path()
    ..addOval(Rect.fromCircle(center: const Offset(12, 9), radius: 2))
    ..moveTo(9.5, 18)
    ..lineTo(14.5, 18)
    ..moveTo(8, 22)
    ..lineTo(12, 11)
    ..lineTo(16, 22);

  static final _inner = Path()
    ..moveTo(7.8, 4.7)
    ..arcToPoint(
      const Offset(7, 12.2),
      radius: const Radius.circular(6.14),
      clockwise: false,
    )
    ..moveTo(16.2, 4.8)
    ..cubicTo(18.2, 6.8, 18.46, 9.91, 17, 12.27);

  static final _outer = Path()
    ..moveTo(4.9, 16.1)
    ..cubicTo(1, 12.2, 1, 5.8, 4.9, 1.9)
    ..moveTo(19.1, 1.9)
    ..arcToPoint(
      const Offset(19.1, 16),
      radius: const Radius.circular(9.96),
      clockwise: true,
    );

  /// A wave's opacity [delay] ms into the scan: it brightens over the first
  /// 30% of the cycle and fades back by 70%.
  double _wave(int delay) {
    if (!moving) return 1;
    final cycle = scan.duration!.inMilliseconds;
    final at = ((scan.value * cycle - delay) % cycle) / cycle;
    if (at < 0.3) return 0.25 + 0.75 * Curves.easeInOut.transform(at / 0.3);
    if (at < 0.7) {
      return 1 - 0.75 * Curves.easeInOut.transform((at - 0.3) / 0.4);
    }
    return 0.25;
  }

  @override
  void paint(Canvas canvas, Size size) {
    const glyph = 13.0;
    canvas.translate((size.width - glyph) / 2, (size.height - glyph) / 2);
    canvas.scale(glyph / 24);
    Paint stroke(double opacity) => Paint()
      ..color = color.withValues(alpha: color.a * opacity)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(_mast, stroke(1));
    canvas.drawPath(_inner, stroke(_wave(0)));
    canvas.drawPath(_outer, stroke(_wave(200)));
  }

  @override
  bool shouldRepaint(_TowerPainter old) =>
      old.color != color || old.moving != moving;
}

/// The ring that spreads from the tile as a device joins and fades on its
/// way out; without motion it only fades.
class _PingPainter extends CustomPainter {
  final AnimationController ping;
  final Color color;
  final bool still;

  _PingPainter({required this.ping, required this.color, required this.still})
    : super(repaint: ping);

  @override
  void paint(Canvas canvas, Size size) {
    if (!ping.isAnimating) return;
    final t = Curves.easeOut.transform(ping.value);
    final scale = still ? 1.0 : 0.6 + t;
    final center = size.center(Offset.zero);
    final ring = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: center,
        width: (size.width + 12) * scale,
        height: (size.height + 12) * scale,
      ),
      Radius.circular(12 * scale),
    );
    canvas.drawRRect(
      ring,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = color.withValues(alpha: 1 - t),
    );
  }

  @override
  bool shouldRepaint(_PingPainter old) =>
      old.color != color || old.still != still;
}

/// The springy ease a digit rolls on.
const _roll = Cubic(0.3, 1.25, 0.5, 1);

/// A count whose digits roll on their own when it changes: only the ones
/// that differ move, each a beat after the one before it.
class _RollingCount extends StatelessWidget {
  final int value;
  final TextStyle style;

  const _RollingCount({required this.value, required this.style});

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final digits = '$value';
    final line = style.fontSize! * 1.3;
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (bounds) => const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color(0x00000000),
          Color(0xFF000000),
          Color(0xFF000000),
          Color(0x00000000),
        ],
        stops: [0, 0.14, 0.86, 1],
      ).createShader(bounds),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < digits.length; i++)
            _Digit(
              key: ValueKey(digits.length - i),
              digit: int.parse(digits[i]),
              delay: still ? 0 : i * 45,
              duration: still ? 0 : 900,
              line: line,
              style: style,
            ),
        ],
      ),
    );
  }
}

/// One digit of a [_RollingCount]: a column of 0 to 9 that slides to
/// [digit] behind a window one line tall.
class _Digit extends StatelessWidget {
  final int digit;
  final int delay;
  final int duration;
  final double line;
  final TextStyle style;

  const _Digit({
    super.key,
    required this.digit,
    required this.delay,
    required this.duration,
    required this.line,
    required this.style,
  });

  @override
  Widget build(BuildContext context) {
    final total = delay + duration;
    return ClipRect(
      child: SizedBox(
        height: line,
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: digit.toDouble()),
          duration: Duration(milliseconds: total),
          curve: total == 0
              ? Curves.linear
              : Interval(delay / total, 1, curve: _roll),
          builder: (context, at, column) => Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              Opacity(opacity: 0, child: Text('0', style: style)),
              Positioned(left: 0, right: 0, top: -at * line, child: column!),
            ],
          ),
          child: ExcludeSemantics(
            child: Column(
              children: [
                for (var n = 0; n < 10; n++)
                  SizedBox(
                    height: line,
                    child: Center(child: Text('$n', style: style)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A button at the bar's end. The [last] one follows the bar's rounded
/// corner; without [onTap] it rests, dimmed.
class _EndButton extends StatefulWidget {
  final IconData icon;
  final double size;
  final String tooltip;

  /// The icon's color on hover and focus, when not the ink.
  final Color? hoverInk;
  final bool last;
  final VoidCallback? onTap;

  const _EndButton({
    required this.icon,
    this.size = 13,
    required this.tooltip,
    this.hoverInk,
    this.last = false,
    required this.onTap,
  });

  @override
  State<_EndButton> createState() => _EndButtonState();
}

class _EndButtonState extends State<_EndButton> {
  bool _hovered = false;
  bool _focused = false;

  void _tap() => widget.onTap?.call();

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = isDark ? ColorTokens.primaryLight : ColorTokens.primary;
    final muted = ColorTokens.mutedText(context);
    final enabled = widget.onTap != null;
    final lit = (_hovered || _focused) && enabled;
    final shape = widget.last
        ? const BorderRadius.horizontal(right: Radius.circular(8))
        : BorderRadius.zero;
    return Tooltip(
      message: widget.tooltip,
      child: FocusableActionDetector(
        mouseCursor: enabled
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        onShowHoverHighlight: (on) => setState(() => _hovered = on),
        onShowFocusHighlight: (on) => setState(() => _focused = on),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              _tap();
              return null;
            },
          ),
        },
        child: Semantics(
          button: true,
          enabled: enabled,
          child: GestureDetector(
            onTap: _tap,
            behavior: HitTestBehavior.opaque,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              width: 30,
              height: 28,
              decoration: BoxDecoration(
                borderRadius: shape,
                color: lit
                    ? (isDark
                          ? Colors.white.withValues(alpha: 0.06)
                          : Colors.black.withValues(alpha: 0.05))
                    : Colors.transparent,
              ),
              foregroundDecoration: _focused
                  ? BoxDecoration(
                      borderRadius: shape,
                      border: Border.all(color: accent, width: 2),
                    )
                  : null,
              child: Icon(
                widget.icon,
                size: widget.size,
                color: lit
                    ? widget.hoverInk ??
                          (isDark
                              ? ColorTokens.lightBackground
                              : ColorTokens.darkNeutral)
                    : enabled
                    ? muted
                    : muted.withValues(alpha: muted.a * 0.45),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
