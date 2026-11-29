import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/chrome_palette.dart';
import '../../../../core/utils/scroll/smooth_scroll_controller.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../round/provider/round_providers.dart';
import 'rule_card.dart';

/// The rules as cards, with how many requests each one answered on the
/// device (from the Mock Audit log).
class RuleList extends ConsumerStatefulWidget {
  final String? selectedId;
  final ValueChanged<String> onSelect;

  const RuleList({super.key, required this.selectedId, required this.onSelect});

  @override
  ConsumerState<RuleList> createState() => _RuleListState();
}

class _RuleListState extends ConsumerState<RuleList> {
  final _scroll = SmoothScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = ChromePalette.of(context);
    final rules = ref.watch(mockRulesProvider);
    final hits = <String, (int, int)>{};
    for (final e in ref.watch(mockAuditEntriesProvider)) {
      if (e.matchedRuleId.isEmpty) continue;
      final (n, last) = hits[e.matchedRuleId] ?? (0, 0);
      hits[e.matchedRuleId] = (n + 1, math.max(last, e.timestamp));
    }
    final paused = rules.where((r) => !r.enabled).length;
    final style = DefaultTextStyle.of(
      context,
    ).style.copyWith(fontSize: 12.5, height: 1.3);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 8),
          child: Row(
            children: [
              Text(
                S.of(context).mockRuleCount(rules.length),
                style: style.copyWith(
                  fontWeight: FontWeight.w600,
                  color: p.text,
                ),
              ),
              const Spacer(),
              if (paused > 0)
                Text(
                  S.of(context).mockRulesPaused(paused),
                  style: style.copyWith(color: p.textMuted),
                ),
            ],
          ),
        ),
        Expanded(
          child: ListView.separated(
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
            itemCount: rules.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (context, i) {
              final rule = rules[i];
              final (count, last) = hits[rule.id] ?? (0, 0);
              return RuleCard(
                key: ValueKey(rule.id),
                rule: rule,
                selected: rule.id == widget.selectedId,
                hits: count,
                lastHitAt: count == 0 ? null : last,
                onTap: () => widget.onSelect(rule.id),
                onToggle: (v) =>
                    ref.read(mockRulesProvider.notifier).toggle(rule.id, v),
              );
            },
          ),
        ),
      ],
    );
  }
}
