import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' as rendering;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../components/feedback/empty_state_with_pulse.dart';
import '../../../../components/layout/segmented_tab_bar.dart';
import '../../../../components/lists/stable_list_view.dart';
import '../../../../components/lists/read_row.dart';
import '../../../../components/misc/jump_to_latest_fab.dart';
import '../../../../core/routes/listen_while_shown.dart';
import '../../../../core/routes/page_hooks.dart';
import '../../../../core/theme/theme_provider.dart';
import '../../../../core/utils/scroll/smooth_scroll_controller.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../../models/network/network_entry.dart';
import '../../../breakpoints/presentation/breakpoints_panel.dart';
import '../../../breakpoints/provider/breakpoint_providers.dart';
import '../../../round/presentation/mock_audit_panel.dart';
import '../../../round/presentation/protocol_panel.dart';
import '../../../round/provider/round_providers.dart';
import '../../provider/network_providers.dart';
import '../request/http_no_match.dart';
import '../request/request_card.dart';
import '../request/request_detail_panel.dart';
import '../toolbar/toolbar.dart';

/// Top-level Network Inspector page. Composes:
///
/// - [Toolbar] — title, count, method + source filters, search, actions
/// - A tab strip with 4 tabs: HTTP (the legacy stream), Protocols
///   (GraphQL + WebSocket + gRPC), Mock Audit (read-only) and Breakpoints
/// - [RequestCard] list — the streaming network requests
/// - [RequestDetailPanel] — slides in when a row is selected
///
/// Owns the page-level state: scroll controller, selection, auto-scroll,
/// and the in-memory entry cache populated from
/// [filteredNetworkEntriesProvider].
class NetworkInspectorPage extends ConsumerStatefulWidget {
  const NetworkInspectorPage({super.key});

  @override
  ConsumerState<NetworkInspectorPage> createState() =>
      _NetworkInspectorPageState();
}

class _NetworkInspectorPageState
    extends ConsumerState<NetworkInspectorPage>
    with SingleTickerProviderStateMixin, ListenWhileShown {
  final _scrollController = SmoothScrollController();
  final _entryCount = ValueNotifier<int>(0);
  final _search = TextEditingController();
  bool _autoScroll = true;
  bool _programmaticScroll = false;
  bool _userScrolling = false;
  int _visibleCount = 0;
  int _generation = 0;
  final List<NetworkEntry> _entries = [];
  late final TabController _outerTab;

  @override
  void initState() {
    super.initState();
    _outerTab = TabController(
      length: NetworkTab.values.length,
      vsync: this,
      animationDuration: ref.read(tabAnimationProvider),
    );
    _scrollController.addListener(_onScroll);
    listenWhileShown(
      filteredNetworkEntriesProvider,
      (previous, next) {
        // Network has in-place updates (response arrives for pending request).
        // Always full sync to ensure tiles reflect latest data.
        final grew = next.length > _entries.length;
        final shrunk = next.length < _entries.length;
        final extent = _rowExtent();
        final read = _autoScroll
            ? null
            : readRowOf(
                _scrollController,
                extent: extent,
                count: _visibleCount,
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
        if (grew || shrunk || _autoScroll) _visibleCount = _entries.length;
        _generation++;
        setState(() {});
        if (_autoScroll) _autoScrollIfNeeded();
      },
    );
    // A no-match view may clear the search: the box follows.
    listenWhileShown(networkSearchProvider, (_, next) {
      if (_search.text != next) _search.text = next;
    });
    // The palette or an error asks for a request: open it on the HTTP tab.
    listenWhileShown(revealProvider, (_, next) {
      if (next == null || next.path != '/network') return;
      // Providers can't change while the tree builds, which this may.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(revealProvider.notifier).done();
        ref.read(selectedNetworkIdProvider.notifier).set(next.id);
        _outerTab.index = NetworkTab.http.index;
        _autoScroll = false;
        _programmaticScroll = false;
        setState(() {});
      });
    });
  }

  @override
  void dispose() {
    _outerTab.dispose();
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _entryCount.dispose();
    _search.dispose();
    super.dispose();
  }

  /// About how tall a card is: the list's length over the cards shown.
  double _rowExtent() {
    if (!_scrollController.hasClients || _visibleCount == 0) return 0;
    final pos = _scrollController.position;
    return (pos.maxScrollExtent + pos.viewportDimension - 14) / _visibleCount;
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
  /// still easing to a new request; it resumes once they come to rest at the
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        ListenableBuilder(
          listenable: _outerTab,
          builder: (context, _) => Toolbar(
          tab: NetworkTab.values[_outerTab.index],
          search: _search,
          count: _entryCount,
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
        ),
        const Divider(height: 1),
        _TopTabBar(controller: _outerTab),
        Expanded(
          child: TabBarView(
            controller: _outerTab,
            children: [
              _buildHttpBody(theme),
              const ProtocolPanel(),
              const MockAuditPanel(),
              const BreakpointsPanel(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildHttpBody(ThemeData theme) {
    final scrollDir = ref.watch(scrollDirectionProvider);
    final isReversed = scrollDir == ScrollDirection.top;
    return _entries.isEmpty
        ? HttpNoMatch(
            empty: EmptyStateWithPulse(
              icon: LucideIcons.globe,
              title: S.of(context).noNetworkRequests,
              subtitle: S.of(context).apiCallsAppearHere,
            ),
          )
        : Stack(
            children: [
              Row(
                children: [
                  Expanded(
                    child: NotificationListener<UserScrollNotification>(
                      onNotification: _onUserScroll,
                      child: ListView.custom(
                      controller: _scrollController,
                      reverse: isReversed,
                      padding: const EdgeInsets.fromLTRB(10, 7, 10, 7),
                      childrenDelegate: StableBuilderDelegate(
                        generation: _generation,
                        childCount: _visibleCount,
                        findChildIndexCallback: (key) {
                          if (key is ValueKey<String>) {
                            final idx = _entries
                                .indexWhere((e) => e.id == key.value);
                            return idx == -1 ? null : idx;
                          }
                          return null;
                        },
                        builder: (context, index) {
                          final entry = _entries[index];
                          return RepaintBoundary(
                            key: ValueKey(entry.id),
                            child: Consumer(
                              builder: (context, ref, _) {
                                final selected =
                                    ref.watch(selectedNetworkEntryProvider);
                                final isSelected =
                                    selected?.id == entry.id;
                                return Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 3),
                                  child: RequestCard(
                                  entry: entry,
                                  isSelected: isSelected,
                                  onTap: () {
                                    ref
                                        .read(selectedNetworkIdProvider
                                            .notifier)
                                        .set(isSelected ? null : entry.id);
                                    if (!isSelected && _autoScroll) {
                                      _autoScroll = false;
                                      _programmaticScroll = false;
                                      if (_scrollController.hasClients) {
                                        _scrollController.jumpTo(
                                            _scrollController.offset);
                                      }
                                      setState(() {});
                                    }
                                  },
                                ),
                                );
                              },
                            ),
                          );
                        },
                      ),
                    ),
                    ),
                  ),
                  // Detail panel reacts to selection via Consumer,
                  // without rebuilding the list column.
                  Consumer(
                    builder: (context, ref, _) {
                      final selected =
                          ref.watch(selectedNetworkEntryProvider);
                      if (selected == null) return const SizedBox.shrink();
                      return Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          VerticalDivider(
                              width: 1, color: theme.dividerColor),
                          SizedBox(
                            width: MediaQuery.of(context).size.width * 0.45,
                            child: RequestDetailPanel(
                              key: ValueKey(selected.id),
                              entry: selected,
                              onClose: () {
                                ref
                                    .read(selectedNetworkIdProvider.notifier)
                                    .set(null);
                              },
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ],
              ),
              PositionedJumpToLatestFab(
                scrollController: _scrollController,
                reversed: isReversed,
              ),
            ],
          );
  }
}

/// HTTP / Protocols / Mock Audit, each with how many items it holds.
class _TopTabBar extends ConsumerWidget {
  final TabController controller;
  const _TopTabBar({required this.controller});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loc = S.of(context);
    final http =
        ref.watch(filteredNetworkEntriesProvider.select((e) => e.length));
    final graphql =
        ref.watch(graphqlPageProvider.select((d) => d.shown.length));
    final websocket =
        ref.watch(websocketPageProvider.select((d) => d.shown.length));
    final grpc = ref.watch(grpcPageProvider.select((d) => d.shown.length));
    final mocked =
        ref.watch(mockAuditPageProvider.select((d) => d.shown.length));
    final bar = SegmentedTabBar(
      controller: controller,
      tabs: [
        SegmentedTab(
          icon: LucideIcons.globe,
          label: 'HTTP',
          count: http,
          tooltip: loc.networkTabHttpHint,
        ),
        SegmentedTab(
          icon: LucideIcons.network,
          label: loc.networkTabProtocols,
          count: graphql + websocket + grpc,
          tooltip: loc.networkTabProtocolsHint,
        ),
        SegmentedTab(
          icon: LucideIcons.scrollText,
          label: loc.networkTabMockAudit,
          count: mocked,
          tooltip: loc.networkTabMockAuditHint,
        ),
        SegmentedTab(
          icon: LucideIcons.octagonPause,
          label: loc.networkTabBreakpoints,
          count: ref.watch(breakpointHitsProvider.select((h) => h.length)),
          tooltip: loc.networkTabBreakpointsHint,
        ),
      ],
    );
    return Stack(
      children: [
        bar,
        Positioned(
          top: 0,
          right: 12,
          bottom: 1,
          child: ListenableBuilder(
            listenable: controller,
            builder: (context, _) => controller.index == NetworkTab.http.index
                ? const Align(widthFactor: 1, child: _CardStylePicker())
                : const SizedBox.shrink(),
          ),
        ),
      ],
    );
  }
}

/// Switches the HTTP cards between their three layouts while one is picked:
/// labels leading both lines, a status tile, or the path as a title over a
/// row of labels.
class _CardStylePicker extends ConsumerWidget {
  const _CardStylePicker();

  @override
  Widget build(BuildContext context, WidgetRef ref) => SegmentedTabs(
    tabs: const [
      SegmentedTab(icon: LucideIcons.tags, label: 'A'),
      SegmentedTab(icon: LucideIcons.panelLeft, label: 'B'),
      SegmentedTab(icon: LucideIcons.heading, label: 'C'),
    ],
    index: ref.watch(requestCardStyleProvider),
    onSelect: ref.read(requestCardStyleProvider.notifier).set,
  );
}