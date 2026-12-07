import 'package:flutter/widgets.dart';

import 'smooth_scroll_controller.dart';

/// A [SingleChildScrollView] whose mouse wheel glides like the app's other
/// lists, with its own [SmoothScrollController].
class SmoothScrollView extends StatefulWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;

  const SmoothScrollView({super.key, required this.child, this.padding});

  @override
  State<SmoothScrollView> createState() => _SmoothScrollViewState();
}

class _SmoothScrollViewState extends State<SmoothScrollView> {
  final _controller = SmoothScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    controller: _controller,
    padding: widget.padding,
    child: widget.child,
  );
}
