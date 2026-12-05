// Lucian UX/UI Prompt #048 · MIT License (c) 2026 Seokwoooo · https://lucianlabs.dev/uxui-prompt/#048
import 'package:flutter/widgets.dart';

/// A sideways [SingleChildScrollView] whose ends fade out while content
/// sits past them, as the tab row of Lucian #048 does: 36px fades that ease
/// in and out over 300ms as it scrolls or resizes.
class EdgeFadeScroll extends StatefulWidget {
  final ScrollController? controller;
  final EdgeInsetsGeometry? padding;
  final Widget child;

  const EdgeFadeScroll({
    super.key,
    this.controller,
    this.padding,
    required this.child,
  });

  @override
  State<EdgeFadeScroll> createState() => _EdgeFadeScrollState();
}

class _EdgeFadeScrollState extends State<EdgeFadeScroll> {
  /// Whether content sits past the left and the right end.
  var _past = (false, false);

  bool _measure(ScrollNotification n) => _apply(n.depth, n.metrics);

  bool _apply(int depth, ScrollMetrics m) {
    if (depth != 0) return false;
    final past = (m.extentBefore > 4, m.extentAfter > 4);
    if (past != _past) setState(() => _past = past);
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (n) => _apply(n.depth, n.metrics),
      child: NotificationListener<ScrollUpdateNotification>(
        onNotification: _measure,
        child: TweenAnimationBuilder<Offset>(
          // dx fades the left end, dy the right one.
          tween: Tween(end: Offset(_past.$1 ? 1 : 0, _past.$2 ? 1 : 0)),
          duration: const Duration(milliseconds: 300),
          builder: (context, fade, child) => ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (rect) {
              final edge = (36 / rect.width).clamp(0.0, 0.5);
              return LinearGradient(
                colors: [
                  Color.fromRGBO(0, 0, 0, 1 - fade.dx),
                  const Color(0xFF000000),
                  const Color(0xFF000000),
                  Color.fromRGBO(0, 0, 0, 1 - fade.dy),
                ],
                stops: [0, edge, 1 - edge, 1],
              ).createShader(rect);
            },
            child: child,
          ),
          child: SingleChildScrollView(
            controller: widget.controller,
            scrollDirection: Axis.horizontal,
            padding: widget.padding,
            child: widget.child,
          ),
        ),
      ),
    );
  }
}
