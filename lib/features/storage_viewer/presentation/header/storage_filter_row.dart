import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../components/inputs/toggle_chip.dart';
import '../../../../components/layout/edge_fade_scroll.dart';
import '../../../../core/theme/chrome_palette.dart';
import '../../../../core/utils/scroll/smooth_scroll_controller.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../../models/storage/storage_entry.dart';
import '../../provider/storage_providers.dart';
import '../shared/storage_tokens.dart';

/// Operations in the order the chips list them; any others follow.
const _opOrder = ['write', 'read', 'delete', 'clear'];

/// `write` as `Write`.
String _word(String op) =>
    op.isEmpty ? op : '${op[0].toUpperCase()}${op.substring(1)}';

/// The history's filters: a chip per operation, then one per storage type,
/// each with its count. They scroll sideways when they don't all fit, the
/// ends fading while chips sit past them.
class StorageFilterRow extends ConsumerStatefulWidget {
  const StorageFilterRow({super.key});

  @override
  ConsumerState<StorageFilterRow> createState() => _StorageFilterRowState();
}

class _StorageFilterRowState extends ConsumerState<StorageFilterRow> {
  final _scroll = SmoothScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = ChromePalette.of(context);
    final loc = S.of(context);
    final facets = ref.watch(storageFacetsProvider);
    final hiddenOps = ref.watch(storageHiddenOpsProvider);
    final shownTypes = ref.watch(storageTypeFilterProvider);
    final ops = [
      for (final op in _opOrder)
        if (facets.ops.containsKey(op)) op,
      for (final op in facets.ops.keys.toList()..sort())
        if (!_opOrder.contains(op)) op,
    ];
    final types = [
      for (final t in StorageType.values)
        if (facets.types.containsKey(t)) t,
    ];

    ToggleChip chip({
      required IconData icon,
      required Color color,
      required String label,
      required int count,
      required bool isActive,
      required VoidCallback onTap,
    }) => ToggleChip(
      icon: icon,
      color: color,
      label: label,
      count: count,
      isActive: isActive,
      tooltip: isActive
          ? loc.storageFilterHide(label)
          : loc.storageFilterShow(label),
      onTap: onTap,
    );

    return Align(
      alignment: Alignment.centerLeft,
      child: EdgeFadeScroll(
        controller: _scroll,
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        child: Row(
          children: [
            for (final op in ops)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: chip(
                  icon: storageOpIcon(op),
                  color: storageInk(storageOpColor(op), p.isDark),
                  label: _word(op),
                  count: facets.ops[op]!,
                  isActive: !hiddenOps.contains(op),
                  onTap: () =>
                      ref.read(storageHiddenOpsProvider.notifier).toggle(op),
                ),
              ),
            if (ops.isNotEmpty && types.isNotEmpty)
              Container(
                width: 1,
                height: 16,
                margin: const EdgeInsets.only(left: 2, right: 8),
                color: p.border,
              ),
            for (final type in types)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: chip(
                  icon: LucideIcons.database,
                  color: storageInk(storageTypeColor(type), p.isDark),
                  label: storageTypeName(loc, type),
                  count: facets.types[type]!,
                  isActive: shownTypes.contains(type),
                  onTap: () =>
                      ref.read(storageTypeFilterProvider.notifier).toggle(type),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
