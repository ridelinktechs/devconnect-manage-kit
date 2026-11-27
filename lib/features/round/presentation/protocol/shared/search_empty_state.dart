import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../../l10n/generated/app_localizations.dart';
import '../../../../console/presentation/empty/no_match_state.dart';
import '../../../../network_inspector/provider/network_providers.dart';

/// A Network tab list with no rows: [empty] when the picked device has
/// none, else a way to clear the search that hides its [total] rows.
class SearchEmptyState extends ConsumerWidget {
  final int total;
  final Widget empty;

  const SearchEmptyState({super.key, required this.total, required this.empty});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (total == 0) return empty;
    return NoMatchState(
      title: 'Nothing matches the search',
      subtitle: 'The search hides every entry from this device.',
      fixes: [
        (
          drops: '"${ref.watch(networkSearchProvider)}"',
          label: S.of(context).consoleClearSearch,
          count: total,
          apply: () => ref.read(networkSearchProvider.notifier).set(''),
        ),
      ],
    );
  }
}
