import 'package:flutter/material.dart';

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

class PositionedJumpToLatestFab extends StatelessWidget {
  final ScrollController scrollController;
  final bool reversed;
  final double bottom;

  const PositionedJumpToLatestFab({
    super.key,
    required this.scrollController,
    this.reversed = false,
    this.bottom = 16,
  });

  @override
  Widget build(BuildContext context) {
    return Positioned(
      bottom: bottom,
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

class _JumpToLatestFabState extends State<JumpToLatestFab> {
  bool _scheduledMetricsCheck = false;

  void _scheduleMetricsCheck() {
    if (_scheduledMetricsCheck) return;
    _scheduledMetricsCheck = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _scheduledMetricsCheck = false;
      setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.scrollController,
      builder: (context, _) {
        if (!widget.scrollController.hasClients) return const SizedBox.shrink();
        final pos = widget.scrollController.position;
        if (!pos.hasContentDimensions) {
          _scheduleMetricsCheck();
          return const SizedBox.shrink();
        }
        if (pos.atLatest) return const SizedBox.shrink();

        return _JumpButton(reversed: widget.reversed, onTap: _jump);
      },
    );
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
      await controller.animateTo(
        target,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
      if (!controller.hasClients ||
          (controller.position.pixels - target).abs() > 2.0) {
        return;
      }
    }
  }
}

class _JumpButton extends StatefulWidget {
  final bool reversed;
  final VoidCallback onTap;

  const _JumpButton({required this.reversed, required this.onTap});

  @override
  State<_JumpButton> createState() => _JumpButtonState();
}

class _JumpButtonState extends State<_JumpButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Tooltip(
      message: S.of(context).commonJumpToLatest,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: _hovered
                  ? (isDark
                        ? Colors.white.withValues(alpha: 0.12)
                        : Colors.black.withValues(alpha: 0.10))
                  : (isDark
                        ? Colors.white.withValues(alpha: 0.06)
                        : Colors.black.withValues(alpha: 0.05)),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.06)
                    : Colors.black.withValues(alpha: 0.04),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.08),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  widget.reversed
                      ? Icons.keyboard_arrow_up
                      : Icons.keyboard_arrow_down,
                  size: 18,
                  color: isDark ? Colors.white70 : Colors.black54,
                ),
                const SizedBox(width: 6),
                Text(
                  S.of(context).commonJumpToLatest,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: isDark ? Colors.white70 : Colors.black54,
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
