import 'package:flutter/material.dart';

import '../../core/theme/color_tokens.dart';

/// A tap target the keyboard can reach: Enter or Space runs [onTap], a click
/// runs it and takes focus (so ↑/↓ move on from here), and keyboard focus
/// draws a ring of [radius] over [child].
class FocusableTap extends StatefulWidget {
  final VoidCallback? onTap;
  final double radius;
  final Widget child;

  const FocusableTap({
    super.key,
    required this.onTap,
    this.radius = 8,
    required this.child,
  });

  @override
  State<FocusableTap> createState() => _FocusableTapState();
}

class _FocusableTapState extends State<FocusableTap> {
  final _focus = FocusNode(debugLabel: 'FocusableTap');
  bool _ring = false;

  /// Whether the focus came from a click, which draws no ring; it goes
  /// with the focus, so the keyboard's next stop draws one again.
  bool _clicked = false;

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final onTap = widget.onTap;
    return FocusableActionDetector(
      focusNode: _focus,
      enabled: onTap != null,
      mouseCursor: onTap == null ? MouseCursor.defer : SystemMouseCursors.click,
      onShowFocusHighlight: (on) => setState(() => _ring = on),
      onFocusChange: (on) {
        if (!on && _clicked) setState(() => _clicked = false);
      },
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) => onTap?.call(),
        ),
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap == null
            ? null
            : () {
                setState(() => _clicked = true);
                _focus.requestFocus();
                onTap();
              },
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.radius),
            border: _ring && !_clicked
                ? Border.all(color: ColorTokens.primary, width: 2)
                : null,
          ),
          child: widget.child,
        ),
      ),
    );
  }
}
