import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/chrome_palette.dart';
import '../../../../models/network/breakpoint.dart';
import '../../../settings/presentation/controls/segmented_picker.dart';
import '../../../settings/presentation/controls/stretch_switch.dart';
import '../../provider/breakpoint_providers.dart';

const _methods = ['*', 'GET', 'POST', 'PUT', 'PATCH', 'DELETE'];

/// One breakpoint rule, edited in place. The URL pattern is checked as it
/// is typed and reaches the devices on Enter or when the box loses focus,
/// so a half-typed pattern never pauses the app's requests.
class BreakpointRuleRow extends ConsumerStatefulWidget {
  final BreakpointRule rule;

  const BreakpointRuleRow({super.key, required this.rule});

  @override
  ConsumerState<BreakpointRuleRow> createState() => _BreakpointRuleRowState();
}

class _BreakpointRuleRowState extends ConsumerState<BreakpointRuleRow> {
  late final _pattern = TextEditingController(text: widget.rule.urlPattern);
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _commit();
    });
  }

  @override
  void dispose() {
    _pattern.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _update(BreakpointRule rule) =>
      ref.read(breakpointRulesProvider.notifier).update(rule);

  void _commit() {
    if (!mounted) return;
    final text = _pattern.text.trim();
    if (text == widget.rule.urlPattern ||
        breakpointPatternError(text) != null) {
      return;
    }
    _update(widget.rule.copyWith(urlPattern: text));
  }

  @override
  Widget build(BuildContext context) {
    final p = ChromePalette.of(context);
    final rule = widget.rule;
    final error = breakpointPatternError(_pattern.text);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: StretchSwitch(
                  value: rule.enabled,
                  onChanged: (on) => _update(rule.copyWith(enabled: on)),
                ),
              ),
              const SizedBox(width: 8),
              DropdownButton<String>(
                value: rule.method,
                items: [
                  for (final m in {..._methods, rule.method})
                    DropdownMenuItem(
                      value: m,
                      child: Text(m == '*' ? 'Any' : m),
                    ),
                ],
                onChanged: (m) =>
                    m == null ? null : _update(rule.copyWith(method: m)),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _pattern,
                  focusNode: _focus,
                  style: chromeMono(context, size: 12, color: p.text),
                  decoration: InputDecoration(
                    hintText: r'URL regex, e.g. /api/users/\d+',
                    isDense: true,
                    errorText: error,
                    errorMaxLines: 2,
                  ),
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => _commit(),
                ),
              ),
              IconButton(
                tooltip: 'Delete rule',
                icon: const Icon(LucideIcons.trash2, size: 14),
                onPressed: () =>
                    ref.read(breakpointRulesProvider.notifier).remove(rule.id),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SegmentedPicker<String>(
            segments: const [
              (value: 'request', label: 'Request', icon: null),
              (value: 'response', label: 'Response', icon: null),
              (value: 'both', label: 'Both', icon: null),
            ],
            value: rule.stage,
            onChanged: (s) => _update(rule.copyWith(stage: s)),
          ),
        ],
      ),
    );
  }
}
