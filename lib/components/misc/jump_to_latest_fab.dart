// Lucian UX/UI Prompt #384 · MIT License (c) 2026 Seokwoooo · https://lucianlabs.dev/uxui-prompt/#384
import 'dart:developer' as developer;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/theme/color_tokens.dart';
import '../../l10n/generated/app_localizations.dart';

/// Where a list's newest entry is. Lists keep their entries oldest first
/// and show the newest on top by flipping the axis (`reverse: true`), so in
/// either order the newest entry sits at the max scroll extent.
extension LatestEdge on ScrollPosition {
  /// How far the view is from the newest entry.
  double get fromLatest => maxScrollExtent - pixels;

  /// Whether the view is at the newest entry.
  bool get atLatest => fromLatest <= 2.0;

  /// The offset that centers row [index] of [extent]-tall rows after
  /// [padding]: row 0 sits at offset 0 in either order.
  double centering(int index, double extent, {double padding = 0}) =>
      (padding + (index + 0.5) * extent - viewportDimension / 2).clamp(
        minScrollExtent,
        maxScrollExtent,
      );
}

/// The springy ease the pill slides in on.
const _spring = Cubic(0.34, 1.45, 0.64, 1);

/// A liquid glass pill that takes the list back to its newest entry. It
/// slides in from the newest edge once the view leaves that entry, and back
/// out when the view returns; [reversed] lists have that edge on top.
class JumpToLatestFab extends StatefulWidget {
  final ScrollController scrollController;
  final bool reversed;

  const JumpToLatestFab({
    super.key,
    required this.scrollController,
    this.reversed = false,
  });

  @override
  State<JumpToLatestFab> createState() => _JumpToLatestFabState();
}

/// [JumpToLatestFab] centered on a Stack's newest edge, [inset] from it.
class PositionedJumpToLatestFab extends StatelessWidget {
  final ScrollController scrollController;
  final bool reversed;
  final double inset;

  const PositionedJumpToLatestFab({
    super.key,
    required this.scrollController,
    this.reversed = false,
    this.inset = 16,
  });

  @override
  Widget build(BuildContext context) {
    return Positioned(
      top: reversed ? inset : null,
      bottom: reversed ? null : inset,
      left: 0,
      right: 0,
      child: Center(
        child: JumpToLatestFab(
          scrollController: scrollController,
          reversed: reversed,
        ),
      ),
    );
  }
}

class _JumpToLatestFabState extends State<JumpToLatestFab>
    with SingleTickerProviderStateMixin {
  late final _slide = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 550),
  );
  late final _eased = CurvedAnimation(
    parent: _slide,
    curve: _spring,
    reverseCurve: _spring.flipped,
  );
  bool _still = false;
  bool _checkQueued = false;

  @override
  void initState() {
    super.initState();
    widget.scrollController.addListener(_update);
    _checkLater();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  }

  @override
  void didUpdateWidget(JumpToLatestFab old) {
    super.didUpdateWidget(old);
    if (old.scrollController != widget.scrollController) {
      old.scrollController.removeListener(_update);
      widget.scrollController.addListener(_update);
    }
    _checkLater();
  }

  @override
  void dispose() {
    widget.scrollController.removeListener(_update);
    _eased.dispose();
    _slide.dispose();
    super.dispose();
  }

  /// Checks again once the list has laid out, for the changes in its length
  /// that no scrolling announces.
  void _checkLater() {
    if (_checkQueued) return;
    _checkQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkQueued = false;
      if (mounted) _update();
    });
  }

  /// Slides the pill in while the view is away from the newest entry, and
  /// out once it is back.
  void _update() {
    final controller = widget.scrollController;
    if (controller.hasClients && !controller.position.hasContentDimensions) {
      _checkLater();
      return;
    }
    final away = controller.hasClients && !controller.position.atLatest;
    if (_still) {
      _slide.value = away ? 1 : 0;
    } else if (away != _slide.status.isForwardOrCompleted) {
      away ? _slide.forward() : _slide.reverse();
    }
  }

  /// Goes to the newest entry. A page shows the entries it held back while
  /// scrolled away as the view nears the end, which moves the end: it goes
  /// on until the end stays put, unless the user scrolls meanwhile.
  Future<void> _jump() async {
    final controller = widget.scrollController;
    for (var i = 0; i < 10; i++) {
      if (!controller.hasClients) return;
      final position = controller.position;
      if (!position.hasContentDimensions || position.atLatest) return;
      final target = position.maxScrollExtent;
      if (_still) {
        controller.jumpTo(target);
      } else {
        await controller.animateTo(
          target,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
      if (!controller.hasClients ||
          (controller.position.pixels - target).abs() > 2.0) {
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final from = widget.reversed ? -120.0 : 120.0;
    return AnimatedBuilder(
      animation: _eased,
      builder: (context, child) {
        if (_slide.isDismissed) return const SizedBox.shrink();
        final shown = _slide.status.isForwardOrCompleted;
        return Transform.translate(
          offset: Offset(0, (1 - _eased.value) * from),
          child: IgnorePointer(
            ignoring: !shown,
            child: ExcludeFocus(excluding: !shown, child: child!),
          ),
        );
      },
      child: _GlassPill(reversed: widget.reversed, onTap: _jump),
    );
  }
}

/// The shader that turns the backdrop into liquid glass, once loaded.
ui.FragmentProgram? _lens;
Future<void>? _lensLoading;

/// Loads [_lens] where image filters can run shaders (Impeller); elsewhere
/// the pill stays frosted glass.
Future<void> _loadLens() =>
    _lensLoading ??= ui.ImageFilter.isShaderFilterSupported
    ? ui.FragmentProgram.fromAsset('shaders/liquid_glass.frag').then<void>(
        (program) => _lens = program,
        onError: (Object error) => developer.log(
          'Liquid glass shader could not load',
          name: 'DevConnect',
          error: error,
        ),
      )
    : Future<void>.value();

/// The pill: clear liquid glass the list shows through, whose rim pulls in
/// the rows around it, with the way to the newest entry on it. The glass
/// lights up under the pointer and a press squeezes it. Where the shader
/// cannot run it is frosted glass, and with high contrast on it is solid.
class _GlassPill extends StatefulWidget {
  final bool reversed;
  final VoidCallback onTap;

  const _GlassPill({required this.reversed, required this.onTap});

  @override
  State<_GlassPill> createState() => _GlassPillState();
}

class _GlassPillState extends State<_GlassPill>
    with SingleTickerProviderStateMixin {
  late final _glow = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
  );
  Offset? _pointer;
  bool _hovered = false;
  bool _pressed = false;
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    if (_lens == null) {
      _loadLens().then((_) {
        if (mounted && _lens != null) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _glow.dispose();
    super.dispose();
  }

  void _hover(bool on) {
    setState(() => _hovered = on);
    on ? _glow.forward() : _glow.reverse();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final solid = MediaQuery.maybeHighContrastOf(context) ?? false;
    final accent = isDark ? ColorTokens.primaryLight : ColorTokens.primary;
    final ink = isDark
        ? Colors.white.withValues(alpha: 0.96)
        : ColorTokens.darkNeutral;
    final halo = [
      Shadow(
        color: isDark ? const Color(0x8C000000) : const Color(0xD9FFFFFF),
        blurRadius: 8,
      ),
    ];
    final content = SizedBox(
      height: 36,
      child: Padding(
        padding: const EdgeInsets.only(left: 13, right: 16),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              widget.reversed ? LucideIcons.arrowUp : LucideIcons.arrowDown,
              size: 14,
              color: ink,
              shadows: halo,
            ),
            const SizedBox(width: 7),
            Text(
              S.of(context).commonJumpToLatest,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.1,
                color: ink,
                shadows: halo,
              ),
            ),
          ],
        ),
      ),
    );
    final lens = _lens;
    final Widget glass;
    if (solid) {
      glass = DecoratedBox(
        decoration: ShapeDecoration(
          color: isDark ? ColorTokens.darkBackground : Colors.white,
          shape: StadiumBorder(
            side: BorderSide(color: ColorTokens.hairline(context)),
          ),
        ),
        child: content,
      );
    } else if (lens != null) {
      glass = AnimatedBuilder(
        animation: _glow,
        builder: (context, child) => _Lens(
          program: lens,
          optics: (
            pressed: _pressed,
            pointer: _pointer,
            glow: _glow.value,
            isDark: isDark,
            pixelRatio: MediaQuery.devicePixelRatioOf(context),
          ),
          child: child,
        ),
        child: content,
      );
    } else {
      glass = _Frost(isDark: isDark, lit: _hovered || _focused, child: content);
    }

    return Semantics(
      button: true,
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        onShowHoverHighlight: _hover,
        onShowFocusHighlight: (on) => setState(() => _focused = on),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onTap();
              return null;
            },
          ),
        },
        child: GestureDetector(
          onTap: widget.onTap,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          child: AnimatedScale(
            scale: _pressed && !still ? 0.96 : 1,
            duration: const Duration(milliseconds: 120),
            curve: Curves.easeOut,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                CustomPaint(
                  painter: _DropPainter(isDark: isDark),
                  child: MouseRegion(
                    onHover: (event) =>
                        setState(() => _pointer = event.localPosition),
                    child: glass,
                  ),
                ),
                if (_focused)
                  Positioned.fill(
                    left: -5,
                    top: -5,
                    right: -5,
                    bottom: -5,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: ShapeDecoration(
                          shape: StadiumBorder(
                            side: BorderSide(color: accent, width: 2),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// What the lens paints with: whether a press squeezes it, and where the
/// pointer lights it and how much.
typedef _Optics = ({
  bool pressed,
  Offset? pointer,
  double glow,
  bool isDark,
  double pixelRatio,
});

/// Its child on liquid glass: the backdrop behind a capsule the child's
/// size, run through the liquid glass shader.
class _Lens extends SingleChildRenderObjectWidget {
  final ui.FragmentProgram program;
  final _Optics optics;

  const _Lens({required this.program, required this.optics, super.child});

  @override
  _RenderLens createRenderObject(BuildContext context) =>
      _RenderLens(program.fragmentShader(), optics);

  @override
  void updateRenderObject(BuildContext context, _RenderLens renderObject) {
    renderObject.optics = optics;
  }
}

class _RenderLens extends RenderProxyBox {
  _RenderLens(this._shader, this._optics);

  /// How much of the capsule's half height its rim takes.
  static const _rim = 0.55;

  /// How far the rim reaches out for the rows around the capsule, and the
  /// frost's radius, in logical pixels.
  static const _reach = 10.0;
  static const _frost = 1.2;

  final ui.FragmentShader _shader;
  _Optics _optics;

  set optics(_Optics value) {
    if (value == _optics) return;
    _optics = value;
    markNeedsPaint();
  }

  @override
  bool get alwaysNeedsCompositing => true;

  @override
  void paint(PaintingContext context, Offset offset) {
    final optics = _optics;
    final ratio = optics.pixelRatio;
    // The backdrop is the whole screen, so the shader needs the capsule
    // where it sits there, in physical pixels.
    final toScreen = getTransformTo(null);
    final pane = MatrixUtils.transformRect(toScreen, Offset.zero & size);
    final scale = pane.height / size.height;
    final pointer = MatrixUtils.transformPoint(
      toScreen,
      optics.pointer ?? Offset.zero,
    );
    final lengths = [
      pane.left,
      pane.top,
      pane.width,
      pane.height,
      pane.height / 2,
      pane.height / 2 * _rim,
      (optics.pressed ? _reach * 1.4 : _reach) * scale,
      _frost * scale,
    ];
    for (var i = 0; i < lengths.length; i++) {
      _shader.setFloat(2 + i, lengths[i] * ratio);
    }
    _shader
      ..setFloat(10, pointer.dx * ratio)
      ..setFloat(11, pointer.dy * ratio)
      ..setFloat(12, optics.pointer == null ? 0 : optics.glow)
      ..setFloat(13, optics.isDark ? 1 : 0);
    final bounds = Offset.zero & size;
    layer = context.pushClipRRect(
      needsCompositing,
      offset,
      bounds,
      RRect.fromRectAndRadius(bounds, Radius.circular(size.height / 2)),
      (context, offset) => context.pushLayer(
        BackdropFilterLayer(filter: ui.ImageFilter.shader(_shader)),
        super.paint,
        offset,
      ),
      oldLayer: layer as ClipRRectLayer?,
    );
  }

  @override
  void dispose() {
    _shader.dispose();
    super.dispose();
  }
}

/// Frosted glass, where the liquid glass shader cannot run: the backdrop
/// blurred, a light tint over it, and a rim.
class _Frost extends StatelessWidget {
  final bool isDark;
  final bool lit;
  final Widget child;

  const _Frost({required this.isDark, required this.lit, required this.child});

  @override
  Widget build(BuildContext context) {
    final (Color top, Color bottom) = isDark
        ? (
            Colors.white.withValues(alpha: lit ? 0.15 : 0.09),
            Colors.white.withValues(alpha: lit ? 0.10 : 0.04),
          )
        : (
            Colors.white.withValues(alpha: lit ? 0.72 : 0.58),
            Colors.white.withValues(alpha: lit ? 0.58 : 0.44),
          );
    return CustomPaint(
      foregroundPainter: _RimPainter(isDark: isDark, lit: lit),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 7, sigmaY: 7),
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [top, bottom],
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// The shadow the glass drops, kept outside it so none shows through.
class _DropPainter extends CustomPainter {
  final bool isDark;

  const _DropPainter({required this.isDark});

  @override
  void paint(Canvas canvas, Size size) {
    final shape = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(size.height / 2),
    );
    canvas.save();
    canvas.clipPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect((Offset.zero & size).inflate(48))
        ..addRRect(shape),
    );
    canvas.drawRRect(
      shape.shift(const Offset(0, 8)).deflate(3),
      Paint()
        ..color = isDark ? const Color(0x99000000) : const Color(0x1C101828)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
    );
    canvas.drawRRect(
      shape.shift(const Offset(0, 1.5)),
      Paint()
        ..color = isDark ? const Color(0x66000000) : const Color(0x0F101828)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_DropPainter old) => old.isDark != isDark;
}

/// The frosted glass's rim: light along its top edge fading down its sides,
/// and in light mode a hairline that keeps it off the white list.
class _RimPainter extends CustomPainter {
  final bool isDark;
  final bool lit;

  const _RimPainter({required this.isDark, required this.lit});

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    final shape = RRect.fromRectAndRadius(
      bounds,
      Radius.circular(size.height / 2),
    ).deflate(0.5);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    if (isDark) {
      canvas.drawRRect(
        shape,
        stroke
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.white.withValues(alpha: lit ? 0.42 : 0.30),
              Colors.white.withValues(alpha: lit ? 0.12 : 0.07),
            ],
          ).createShader(bounds),
      );
      return;
    }
    canvas.drawRRect(
      shape,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = Colors.black.withValues(alpha: lit ? 0.10 : 0.08),
    );
    canvas.drawRRect(
      shape.deflate(1),
      stroke
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.center,
          colors: [Color(0xFFFFFFFF), Color(0x00FFFFFF)],
        ).createShader(bounds),
    );
  }

  @override
  bool shouldRepaint(_RimPainter old) => old.isDark != isDark || old.lit != lit;
}
