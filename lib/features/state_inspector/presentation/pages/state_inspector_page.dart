import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' as rendering;
import '../../../../l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../components/feedback/empty_state_with_pulse.dart';
import '../../../../components/feedback/no_device_hint.dart';
import '../../../../components/layout/keep_alive_page.dart';
import '../../../../core/routes/listen_while_shown.dart';
import '../../../../core/routes/page_hooks.dart';
import '../../../../core/theme/theme_provider.dart';
import '../../../../models/state/state_change.dart';
import '../../../../components/lists/stable_list_view.dart';
import '../../../../components/lists/read_row.dart';
import '../../../../components/misc/jump_to_latest_fab.dart';
import '../../../../core/utils/scroll/smooth_scroll_controller.dart';
import '../../../../core/utils/ui/toast_utils.dart';
import '../../../../server/providers/server_providers.dart';
import '../../../console/presentation/empty/no_match_state.dart';
import '../../provider/state_providers.dart';
import '../../provider/state_tools_providers.dart';
import '../detail/state_detail_panel.dart';
import '../event_row/state_change_tile.dart';
import '../header/state_manager_tab_bar.dart';
import '../header/toolbar.dart';
import '../widgets/state_tools_panel.dart';

class StateInspectorPage extends ConsumerStatefulWidget {
  const StateInspectorPage({super.key});

  @override
  ConsumerState<StateInspectorPage> createState() =>
      _StateInspectorPageState();
}

class _StateInspectorPageState extends ConsumerState<StateInspectorPage>
    with ListenWhileShown {
  final ScrollController _scrollController = SmoothScrollController();
  final _entryCount = ValueNotifier<int>(0);
  final _search = TextEditingController();
  Set<String> _fresh = const {};
  bool _autoScroll = true;
  bool _programmaticScroll = false;
  bool _userScrolling = false;
  int _visibleCount = 0;
  int _generation = 0;
  final List<StateChange> _entries = [];

  @override
  void initState() {
    super.initState();
    PageHooks.closeDetail['/state'] = () {
      if (ref.read(selectedStateChangeIdProvider) == null) return false;
      ref.read(selectedStateChangeIdProvider.notifier).set(null);
      return true;
    };
    _scrollController.addListener(_onScroll);
    listenWhileShown(
      filteredStateChangesProvider,
      (previous, next) {
        final known = {for (final e in _entries) e.id};
        _fresh = previous == null || next.length <= _entries.length
            ? const {}
            : {for (final e in next) if (!known.contains(e.id)) e.id};
        final extent = stateRowExtent(ref.read(stateRowStyleProvider));
        final read = _autoScroll
            ? null
            : readRowOf(
                _scrollController,
                extent: extent,
                count: _entries.length,
                idAt: (i) => _entries[i].id,
              );
        _entries..clear()..addAll(next);
        keepReadRow(
          _scrollController,
          read,
          extent: extent,
          indexOf: (id) => _entries.indexWhere((e) => e.id == id),
        );
        _entryCount.value = _entries.length;
        _visibleCount = _entries.length;
        _generation++;
        setState(() {});
        if (_autoScroll) _autoScrollIfNeeded();
        _showRevealed();
      },
    );
    listenWhileShown(revealProvider, (_, next) {
      if (next == null || next.path != '/state') return;
      _revealed = next.id;
      // Providers can't change while the tree builds, which this may.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(revealProvider.notifier).done();
        if (_showRevealed()) return;
        // Hidden by the filters: show every library, drop the search.
        _search.clear();
        ref.read(stateSearchProvider.notifier).set('');
        final managers = ref.read(stateHiddenManagersProvider.notifier);
        for (final key in ref.read(stateHiddenManagersProvider)) {
          managers.toggle(key);
        }
      });
    });
  }

  /// The page's tabs, to bring the Timeline forward for a reveal.
  TabController? _tabs;

  /// The change the palette or an error asked for, until it's listed.
  String? _revealed;

  /// Selects [_revealed] on the Timeline and scrolls to it once it's
  /// listed; true when nothing is left to show.
  bool _showRevealed() {
    final id = _revealed;
    if (id == null) return true;
    final i = _entries.indexWhere((e) => e.id == id);
    if (i < 0) return false;
    _revealed = null;
    _autoScroll = false;
    _programmaticScroll = false;
    _visibleCount = _entries.length;
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(selectedStateChangeIdProvider.notifier).set(id);
      _tabs?.animateTo(0);
      if (!_scrollController.hasClients) return;
      _scrollController.jumpTo(
        _scrollController.position.centering(
          i,
          stateRowExtent(ref.read(stateRowStyleProvider)),
          padding: 8,
        ),
      );
    });
    return true;
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    final atBottom = pos.atLatest;
    final distFromBottom = pos.fromLatest;

    if (!_autoScroll && atBottom && !_userScrolling) {
      _autoScroll = true;
      _visibleCount = _entries.length;
      setState(() {});
      return;
    }

    if (_autoScroll && !_programmaticScroll && distFromBottom > 50.0) {
      _autoScroll = false;
      setState(() {});
      return;
    }

    if (!_autoScroll && _visibleCount < _entries.length) {
      if (distFromBottom < pos.viewportDimension * 1.5) {
        _visibleCount = _entries.length;
        setState(() {});
      }
    }
  }

  /// The user scrolling the list stops auto-scroll at once, even while it is
  /// still easing to a new state change; it resumes once they come to rest at the
  /// newest end.
  bool _onUserScroll(UserScrollNotification n) {
    if (n.depth != 0) return false;
    _userScrolling = n.direction != rendering.ScrollDirection.idle;
    if (_userScrolling && _autoScroll) {
      _autoScroll = false;
      _programmaticScroll = false;
      setState(() {});
    } else if (!_userScrolling) {
      _onScroll();
    }
    return false;
  }

  void _autoScrollIfNeeded() {
    if (!_autoScroll || _programmaticScroll) return;
    _programmaticScroll = true;
    _doAutoScroll();
  }

  void _doAutoScroll() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_autoScroll || !_scrollController.hasClients) {
        _programmaticScroll = false;
        return;
      }
      final pos = _scrollController.position;
      final target = pos.maxScrollExtent;
      if (pos.atLatest) {
        _programmaticScroll = false;
        return;
      }
      _scrollController.animateTo(
        target,
        duration: const Duration(milliseconds: 100),
        curve: Curves.easeOut,
      ).whenComplete(() {
        if (!mounted || !_autoScroll || !_scrollController.hasClients) {
          _programmaticScroll = false;
          return;
        }
        if (!_scrollController.position.atLatest) {
          _doAutoScroll();
        } else {
          _programmaticScroll = false;
        }
      });
    });
  }

  /// No rows: the filters hide them, no device is picked, or none came.
  Widget _empty() {
    final loc = S.of(context);
    final device = ref.watch(selectedDeviceProvider);
    final shows = ref.watch(shownDeviceProvider);
    final all = ref.watch(stateChangesDisplayProvider).items;
    final mine = [
      for (final e in all)
        if (shows(e.deviceId)) e,
    ];
    if (mine.isEmpty) {
      if (device == null && all.isNotEmpty) return const NoDeviceHint();
      return EmptyStateWithPulse(
        icon: LucideIcons.layers,
        title: loc.noStateChanges,
        subtitle: loc.stateChangesAppearHere,
      );
    }
    final hidden = ref.watch(stateHiddenManagersProvider);
    final query = ref.watch(stateSearchProvider).toLowerCase();
    bool managerOk(StateChange e) =>
        !hidden.contains(stateManagerKey(e.stateManagerType));
    bool searchOk(StateChange e) =>
        query.isEmpty ||
        e.actionName.toLowerCase().contains(query) ||
        e.stateManagerType.toLowerCase().contains(query);
    final withAllManagers = mine.where(searchOk).length;
    final withoutSearch = mine.where(managerOk).length;
    void showAllManagers() {
      final managers = ref.read(stateHiddenManagersProvider.notifier);
      for (final key in hidden) {
        managers.toggle(key);
      }
    }

    void clearSearch() {
      _search.clear();
      ref.read(stateSearchProvider.notifier).set('');
    }

    return NoMatchState(
      title: S.of(context).stateNoMatchTitle,
      subtitle: S.of(context).stateNoMatchSubtitle,
      fixes: [
        if (hidden.isNotEmpty && withAllManagers > 0)
          (
            drops: hidden.length <= 2
                ? hidden.join(' · ')
                : '${hidden.first} +${hidden.length - 1}',
            label: S.of(context).stateShowEveryLibrary,
            count: withAllManagers,
            apply: showAllManagers,
          ),
        if (query.isNotEmpty && withoutSearch > 0)
          (
            drops: '"${_search.text}"',
            label: loc.consoleClearSearch,
            count: withoutSearch,
            apply: clearSearch,
          ),
        if (withAllManagers == 0 && withoutSearch == 0)
          (
            drops: loc.consoleResetFilters,
            label: loc.consoleResetFilters,
            count: mine.length,
            apply: () {
              showAllManagers();
              clearSearch();
            },
          ),
      ],
    );
  }

  @override
  void dispose() {
    PageHooks.closeDetail.remove('/state');
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _entryCount.dispose();
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final selected = ref.watch(selectedStateChangeProvider);
    final theme = Theme.of(context);
    final scrollDir = ref.watch(scrollDirectionProvider);
    final isReversed = scrollDir == ScrollDirection.top;

    return DefaultTabController(
      length: 2,
      animationDuration: ref.watch(tabAnimationProvider),
      child: Builder(
        builder: (context) {
          _tabs = DefaultTabController.of(context);
          return Column(
        children: [
          Toolbar(
            totalCount: _entryCount,
            searchController: _search,
            autoScroll: _autoScroll,
            onToggleAutoScroll: () {
              if (_autoScroll) {
                _autoScroll = false;
                _programmaticScroll = false;
                if (_scrollController.hasClients) {
                  _scrollController.jumpTo(_scrollController.offset);
                }
              } else {
                _autoScroll = true;
                _visibleCount = _entries.length;
                _autoScrollIfNeeded();
              }
              setState(() {});
            },
          ),
          const Divider(height: 1),
          const StateManagerTabBar(),
          Expanded(
            child: TabBarView(
              children: [
                KeepAlivePage(child: _buildReduxTab(selected, theme, isReversed)),
                const KeepAlivePage(child: StateToolsPanel()),
              ],
            ),
          ),
        ],
          );
        },
      ),
    );
  }

  Widget _buildReduxTab(dynamic selected, ThemeData theme, bool isReversed) {
    return Column(
      children: [
        Expanded(
          child: _entries.isEmpty
              ? _empty()
              : Stack(
                  children: [
                    Row(
                      children: [
                        // Timeline — full width when no selection
                        Expanded(
                          flex: 2,
                          child: NotificationListener<UserScrollNotification>(
                            onNotification: _onUserScroll,
                            child: ListView.custom(
                            controller: _scrollController,
                            reverse: isReversed,
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            itemExtent: stateRowExtent(ref.watch(stateRowStyleProvider)),
                            childrenDelegate: StableBuilderDelegate(
                              generation: _generation,
                              childCount: _visibleCount,
                              findChildIndexCallback: (key) {
                                if (key is ValueKey<String>) {
                                  final idx = _entries.indexWhere((e) => e.id == key.value);
                                  return idx == -1 ? null : idx;
                                }
                                return null;
                              },
                              builder: (context, index) {
                                final entry = _entries[index];
                                return RepaintBoundary(
                                  key: ValueKey(entry.id),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 10),
                                    child: StateChangeTile(
                                    entry: entry,
                                    fresh: _fresh.contains(entry.id),
                                    onTap: () {
                                      final currentlySelected =
                                          ref.read(selectedStateChangeIdProvider) ==
                                              entry.id;
                                      ref
                                          .read(selectedStateChangeIdProvider.notifier)
                                          .set(currentlySelected ? null : entry.id);
                                      if (!currentlySelected && _autoScroll) {
                                        _autoScroll = false;
                                        _programmaticScroll = false;
                                        if (_scrollController.hasClients) {
                                          _scrollController.jumpTo(_scrollController.offset);
                                        }
                                        setState(() {});
                                      }
                                    },
                                  ),
                                  ),
                                );
                              },
                            ),
                          ),
                          ),
                        ),
                        if (selected != null) ...[
                          VerticalDivider(width: 1, color: theme.dividerColor),
                          Expanded(
                            flex: 3,
                            child: StateDetailPanel(
                              entry: selected,
                              onClose: () => ref
                                  .read(selectedStateChangeIdProvider.notifier)
                                  .set(null),
                              // Time travel: send the app back to the state
                              // after this action.
                              onRestore: () => restoreAppState(
                                context,
                                ref,
                                selected.deviceId,
                                selected.nextState,
                              ),
                              onSnapshot: () {
                                ref.read(stateSnapshotsProvider.notifier).add(
                                      '${selected.actionName} · ${DateFormat.Hms().format(DateTime.fromMillisecondsSinceEpoch(selected.timestamp))}',
                                      selected.deviceId,
                                      selected.nextState,
                                    );
                                showSuccessToast(context,
                                    message: S.of(context).stateSnapshotSaved);
                              },
                            ),
                          ),
                        ],
                      ],
                    ),
                    PositionedJumpToLatestFab(
                      scrollController: _scrollController,
                      reversed: isReversed,
                    ),
                  ],
                ),
        ),
      ],
    );
  }
}
