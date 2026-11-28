import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../l10n/generated/app_localizations.dart';
import '../../../console/presentation/empty/no_match_state.dart';
import '../../provider/network_providers.dart';

const _everySource = {'app', 'library', 'system'};

/// The HTTP tab with no rows: [empty] when the picked device has no
/// requests to show, else each filter that hides them, with how many
/// requests dropping it brings back.
class HttpNoMatch extends ConsumerWidget {
  final Widget empty;

  const HttpNoMatch({super.key, required this.empty});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loc = S.of(context);
    final all = ref.watch(deviceNetworkEntriesProvider);
    final f = ref.watch(networkFiltersProvider);
    int shown({
      bool method = true,
      bool sources = true,
      bool status = true,
      bool search = true,
    }) {
      final g = (
        method: method ? f.method : null,
        sources: sources ? f.sources : _everySource,
        status: status ? f.status : null,
        search: search ? f.search : '',
        searchBodies: f.searchBodies,
      );
      return all.where((e) => networkPasses(e, g)).length;
    }

    final everything = shown(
      method: false,
      sources: false,
      status: false,
      search: false,
    );
    if (everything == 0) return empty;

    void showEveryMethod() =>
        ref.read(networkMethodFilterProvider.notifier).set(null);
    void showEverySource() =>
        ref.read(networkSourceFilterProvider.notifier).set(_everySource);
    void showEveryStatus() =>
        ref.read(networkStatusFilterProvider.notifier).set(null);
    void clearSearch() => ref.read(networkSearchProvider.notifier).set('');

    final hiddenSources = _everySource.difference(f.sources);
    final fixes = <NoMatchFix>[
      if (f.method != null && shown(method: false) > 0)
        (
          drops: f.method!,
          label: loc.networkShowEveryMethod,
          count: shown(method: false),
          apply: showEveryMethod,
        ),
      if (hiddenSources.isNotEmpty && shown(sources: false) > 0)
        (
          drops: [
            for (final s in hiddenSources)
              switch (s) {
                'library' => loc.networkSourceLibrary,
                'system' => loc.networkSourceSystem,
                _ => loc.networkSourceApp,
              },
          ].join(' · '),
          label: loc.networkShowEverySource,
          count: shown(sources: false),
          apply: showEverySource,
        ),
      if (f.status != null && shown(status: false) > 0)
        (
          drops: switch (f.status!) {
            NetworkStatusFilter.success => '2xx',
            NetworkStatusFilter.redirect => '3xx',
            NetworkStatusFilter.error => loc.networkErrors,
          },
          label: loc.networkShowEveryStatus,
          count: shown(status: false),
          apply: showEveryStatus,
        ),
      if (f.search.isNotEmpty && shown(search: false) > 0)
        (
          drops: '"${ref.read(networkSearchProvider)}"',
          label: loc.consoleClearSearch,
          count: shown(search: false),
          apply: clearSearch,
        ),
    ];
    return NoMatchState(
      title: loc.networkNoMatchTitle,
      subtitle: loc.networkNoMatchSubtitle,
      fixes: fixes.isNotEmpty
          ? fixes
          : [
              (
                drops: loc.consoleResetFilters,
                label: loc.consoleResetFilters,
                count: everything,
                apply: () {
                  showEveryMethod();
                  showEverySource();
                  showEveryStatus();
                  clearSearch();
                },
              ),
            ],
    );
  }
}
