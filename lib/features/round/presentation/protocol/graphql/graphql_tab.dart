import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../components/feedback/empty_state.dart';
import '../../../../../l10n/generated/app_localizations.dart';
import '../../../provider/round_providers.dart';
import '../shared/search_empty_state.dart';
import 'graphql_detail.dart';
import 'graphql_row.dart';

class GraphqlTab extends ConsumerWidget {
  const GraphqlTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final page = ref.watch(graphqlPageProvider);
    final entries = page.shown;
    final selectedId = ref.watch(selectedGraphqlIdProvider);
    final selected = selectedId == null
        ? null
        : entries.where((e) => e.id == selectedId).firstOrNull;

    if (entries.isEmpty) {
      return SearchEmptyState(
        total: page.device.length,
        empty: EmptyState(
          icon: LucideIcons.braces,
          title: S.of(context).protocolGraphqlEmptyTitle,
          subtitle: S.of(context).protocolGraphqlEmptySubtitle,
        ),
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: 360,
          child: ListView.separated(
            itemCount: entries.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, i) {
              final entry = entries[i];
              final isSel = entry.id == selectedId;
              return GraphqlRow(
                entry: entry,
                selected: isSel,
                onTap: () =>
                    ref.read(selectedGraphqlIdProvider.notifier).set(entry.id),
              );
            },
          ),
        ),
        const VerticalDivider(width: 1),
        Expanded(
          child: selected == null
              ? EmptyState(
                  icon: LucideIcons.mousePointerClick,
                  title: S.of(context).protocolGraphqlSelect,
                  subtitle: S.of(context).protocolGraphqlSelectHint,
                )
              : GraphqlDetail(entry: selected),
        ),
      ],
    );
  }
}
