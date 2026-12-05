import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../components/layout/segmented_tab_bar.dart';
import '../../../../components/viewers/json_viewer.dart';
import '../../../../core/theme/theme_provider.dart';
import '../../../../l10n/generated/app_localizations.dart';

/// Tree / Pretty viewer with the flat segmented tabs at the top.
///
/// Each instance owns its own [DefaultTabController], so the Before and
/// After tabs in the parent panel keep their Tree/Pretty selection
/// independently.
class StateJsonTabView extends ConsumerWidget {
  final dynamic data;

  const StateJsonTabView({super.key, required this.data});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return DefaultTabController(
      length: 2,
      animationDuration: ref.watch(tabAnimationProvider),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Builder(
                builder: (context) {
                  final tabs = DefaultTabController.of(context);
                  return ListenableBuilder(
                    listenable: tabs,
                    builder: (context, _) => SegmentedTabs(
                      secondary: true,
                      index: tabs.index,
                      onSelect: tabs.animateTo,
                      animate: tabs.animationDuration > Duration.zero,
                      tabs: [
                        SegmentedTab(
                          icon: LucideIcons.listTree,
                          label: S.of(context).tree,
                        ),
                        SegmentedTab(
                          icon: LucideIcons.braces,
                          label: S.of(context).pretty,
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
          Expanded(
            child: TabBarView(
              children: [
                SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: JsonViewer(data: data, initiallyExpanded: true),
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: JsonPrettyViewer(data: data),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
