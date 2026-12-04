// Lucian UX/UI Prompt #048 · MIT License (c) 2026 Seokwoooo · https://lucianlabs.dev/uxui-prompt/#048
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/scroll/smooth_scroll_controller.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../provider/state_providers.dart';
import '../shared/manager_look.dart';
import 'manager_filter_chip.dart';

/// One chip per state library in the timeline, with its count. They scroll
/// sideways on the shared smooth controller when they don't all fit, and
/// an end with chips past it fades out, like the tab row of Lucian #048.
class ManagerFilterRow extends ConsumerStatefulWidget {
  const ManagerFilterRow({super.key});

  @override
  ConsumerState<ManagerFilterRow> createState() => _ManagerFilterRowState();
}

class _ManagerFilterRowState extends ConsumerState<ManagerFilterRow> {
  final _scroll = SmoothScrollController();

  /// Whether chips sit past the left and the right end.
  var _past = (false, false);

  bool _measure(ScrollMetrics m) {
    final past = (m.extentBefore > 4, m.extentAfter > 4);
    if (past != _past) setState(() => _past = past);
    return false;
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final managers = ref.watch(stateManagerCountsProvider);
    final hidden = ref.watch(stateHiddenManagersProvider);
    return Align(
      alignment: Alignment.centerLeft,
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: (n) => _measure(n.metrics),
        child: NotificationListener<ScrollUpdateNotification>(
          onNotification: (n) => _measure(n.metrics),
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
                    Colors.black.withValues(alpha: 1 - fade.dx),
                    Colors.black,
                    Colors.black,
                    Colors.black.withValues(alpha: 1 - fade.dy),
                  ],
                  stops: [0, edge, 1 - edge, 1],
                ).createShader(rect);
              },
              child: child,
            ),
            child: SingleChildScrollView(
              controller: _scroll,
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
              child: Row(
                children: [
                  for (final m in managers)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ManagerFilterChip(
                        look: ManagerLook.of(m.type, S.of(context)),
                        count: m.count,
                        isActive: !hidden.contains(m.key),
                        onTap: () => ref
                            .read(stateHiddenManagersProvider.notifier)
                            .toggle(m.key),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
