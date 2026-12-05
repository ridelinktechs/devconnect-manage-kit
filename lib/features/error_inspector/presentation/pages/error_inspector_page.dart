import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' as rendering;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../components/feedback/empty_state_with_pulse.dart';
import '../../../../components/feedback/no_device_hint.dart';
import '../../../../components/lists/stable_list_view.dart';
import '../../../../components/lists/read_row.dart';
import '../../../../components/misc/jump_to_latest_fab.dart';
import '../../../../core/routes/listen_while_shown.dart';
import '../../../../core/routes/page_hooks.dart';
import '../../../../core/theme/color_tokens.dart';
import '../../../../core/theme/theme_provider.dart';
import '../../../../core/utils/scroll/smooth_scroll_controller.dart';
import '../../../../core/utils/ui/toast_utils.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../../models/log/error_event.dart';
import '../../../../server/providers/server_providers.dart';
import '../../../console/presentation/empty/no_match_state.dart';
import '../../provider/error_providers.dart';
import '../detail/error_detail_panel.dart';
import '../event_row/error_list_item.dart';
import '../header/toolbar.dart';
import '../shared/error_tokens.dart' show errorSeverityLabel, platformLabel;

/// Top-level Error Inspector page. Composes:
///
/// - [Toolbar] — title, error count + pulsing dot, platform filter chips,
///   search field, action group, plus the unified info bar (Total / Fatal /
///   per-platform counts).
/// - [ErrorListItem] list — the streaming error events
/// - [ErrorDetailPanel] — slides in when a row is selected
/// - [EmptyStateWithPulse] — the breathing-shield rich empty state
///   (replaces the bland `EmptyState` icon-only component)
///
/// Owns the page-level state: scroll controller, selection, auto-scroll,
/// search controller, and the in-memory entry cache populated from
/// [filteredErrorEntriesProvider].
class ErrorInspectorPage extends ConsumerStatefulWidget {
  const ErrorInspectorPage({super.key});

  @override
  ConsumerState<ErrorInspectorPage> createState() =>
      _ErrorInspectorPageState();
}

class _ErrorInspectorPageState extends ConsumerState<ErrorInspectorPage>
    with ListenWhileShown {
  final _scrollController = SmoothScrollController();
  final _selectedId = ValueNotifier<String?>(null);
  final _entryCount = ValueNotifier<int>(0);
  final _searchController = TextEditingController();
  bool _autoScroll = true;
  bool _programmaticScroll = false;
  bool _userScrolling = false;
  int _visibleCount = 0;
  int _generation = 0;
  final List<ErrorEvent> _entries = [];

  @override
  void initState() {
    super.initState();
    PageHooks.closeDetail['/errors'] = () {
      if (_selectedId.value == null) return false;
      _selectedId.value = null;
      return true;
    };
    _scrollController.addListener(_onScroll);
    listenWhileShown<List<ErrorEvent>>(
      filteredErrorEntriesProvider,
      (previous, next) {
        final extent = errorRowExtent(ref.read(errorRowStyleProvider));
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
      if (next == null || next.path != '/errors') return;
      _revealed = next.id;
      // Providers can't change while the tree builds, which this may.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(revealProvider.notifier).done();
        if (_showRevealed()) return;
        // Hidden by the filters: show every platform and severity.
        _searchController.clear();
        ref.read(errorSearchProvider.notifier).set('');
        ref
            .read(errorFilterProvider.notifier)
            .set(ErrorPlatform.values.toSet());
        ref
            .read(errorSeverityFilterProvider.notifier)
            .set(ErrorSeverity.values.toSet());
      });
    });
    // Selection changes must also bump generation — StableBuilderDelegate
    // short-circuits shouldRebuild when generation is unchanged, which
    // would otherwise leave the selected row's tint stuck on the
    // previously-selected item.
    _selectedId.addListener(_onSelectionChanged);
  }

  /// The error the palette asked for, until it's listed.
  String? _revealed;

  /// Selects [_revealed] and scrolls to it once it's listed; true when
  /// nothing is left to show.
  bool _showRevealed() {
    final id = _revealed;
    if (id == null) return true;
    final i = _entries.indexWhere((e) => e.id == id);
    if (i < 0) return false;
    _revealed = null;
    _selectedId.value = id;
    _autoScroll = false;
    _programmaticScroll = false;
    _visibleCount = _entries.length;
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      _scrollController.jumpTo(
        _scrollController.position.centering(
          i,
          errorRowExtent(ref.read(errorRowStyleProvider)),
          padding: 6,
        ),
      );
    });
    return true;
  }

  void _onSelectionChanged() {
    if (!mounted) return;
    _generation++;
    setState(() {});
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
  /// still easing to a new error; it resumes once they come to rest at the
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
  void dispose() {
    PageHooks.closeDetail.remove('/errors');
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _selectedId.dispose();
    _entryCount.dispose();
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scrollDir = ref.watch(scrollDirectionProvider);
    final isReversed = scrollDir == ScrollDirection.top;
    final isDark = theme.brightness == Brightness.dark;

    return Column(
      children: [
        Toolbar(
          entryCount: _entryCount,
          searchController: _searchController,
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
        Expanded(
          child: _entries.isEmpty
              ? _empty()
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
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            itemExtent: errorRowExtent(ref.watch(errorRowStyleProvider)),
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
                                      final selectedIdValue =
                                          _selectedId.value;
                                      final isSelected =
                                          selectedIdValue == entry.id;
                                      return ErrorListItem(
                                        entry: entry,
                                        isSelected: isSelected,
                                        onTap: () {
                                          _selectedId.value =
                                              isSelected ? null : entry.id;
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
                                        onCopy: () => _copy(
                                          context,
                                          entry.message,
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
                        // Detail panel
                        ValueListenableBuilder<String?>(
                          valueListenable: _selectedId,
                          builder: (context, selectedIdValue, _) {
                            final selected = selectedIdValue != null
                                ? _entries
                                    .where((e) => e.id == selectedIdValue)
                                    .firstOrNull
                                : null;
                            if (selected == null) {
                              return const SizedBox.shrink();
                            }
                            return Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                VerticalDivider(
                                    width: 1,
                                    color: isDark
                                        ? Colors.white10
                                        : Colors.black12),
                                SizedBox(
                                  width:
                                      MediaQuery.of(context).size.width * 0.35,
                                  child: ErrorDetailPanel(
                                    key: ValueKey(selected.id),
                                    entry: selected,
                                    onClose: () =>
                                        _selectedId.value = null,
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
                ),
        ),
      ],
    );
  }

  /// No rows: the filters hide them, no device is picked, or none came.
  Widget _empty() {
    final device = ref.watch(selectedDeviceProvider);
    final shows = ref.watch(shownDeviceProvider);
    final all = ref.watch(errorEntriesProvider);
    final mine = [
      for (final e in all)
        if (shows(e.deviceId)) e,
    ];
    if (mine.isEmpty) {
      if (device == null && all.isNotEmpty) return const NoDeviceHint();
      return EmptyStateWithPulse(
        icon: LucideIcons.shieldCheck,
        color: ColorTokens.logError,
        title: S.of(context).errorsEmptyTitle,
        subtitle:
            S.of(context).errorsEmptySubtitle,
      );
    }
    final loc = S.of(context);
    final platforms = ref.watch(errorFilterProvider);
    final severities = ref.watch(errorSeverityFilterProvider);
    final query = ref.watch(errorSearchProvider).toLowerCase();
    bool platformOk(ErrorEvent e) => platforms.contains(e.platform);
    bool severityOk(ErrorEvent e) => severities.contains(e.severity);
    bool searchOk(ErrorEvent e) =>
        query.isEmpty ||
        e.message.toLowerCase().contains(query) ||
        (e.source?.toLowerCase().contains(query) ?? false) ||
        (e.stackTrace?.toLowerCase().contains(query) ?? false);
    final withAllPlatforms =
        mine.where((e) => severityOk(e) && searchOk(e)).length;
    final withAllSeverities =
        mine.where((e) => platformOk(e) && searchOk(e)).length;
    final withoutSearch =
        mine.where((e) => platformOk(e) && severityOk(e)).length;
    void showAllPlatforms() => ref
        .read(errorFilterProvider.notifier)
        .set(ErrorPlatform.values.toSet());
    void showAllSeverities() => ref
        .read(errorSeverityFilterProvider.notifier)
        .set(ErrorSeverity.values.toSet());
    void clearSearch() {
      _searchController.clear();
      ref.read(errorSearchProvider.notifier).set('');
    }

    String drops(Iterable<String> names) => names.length <= 2
        ? names.join(' · ')
        : '${names.first} +${names.length - 1}';
    final hiddenPlatforms = [
      for (final p in ErrorPlatform.values)
        if (!platforms.contains(p))
          platformLabel(S.of(context), p).toUpperCase(),
    ];
    final hiddenSeverities = [
      for (final s in ErrorSeverity.values)
        if (!severities.contains(s))
          errorSeverityLabel(S.of(context), s).toUpperCase(),
    ];
    return NoMatchState(
      title: S.of(context).errorsNoMatchTitle,
      subtitle: S.of(context).errorsNoMatchSubtitle,
      fixes: [
        if (hiddenPlatforms.isNotEmpty && withAllPlatforms > 0)
          (
            drops: drops(hiddenPlatforms),
            label: S.of(context).errorsShowEveryPlatform,
            count: withAllPlatforms,
            apply: showAllPlatforms,
          ),
        if (hiddenSeverities.isNotEmpty && withAllSeverities > 0)
          (
            drops: drops(hiddenSeverities),
            label: S.of(context).errorsShowEverySeverity,
            count: withAllSeverities,
            apply: showAllSeverities,
          ),
        if (query.isNotEmpty && withoutSearch > 0)
          (
            drops: '"${_searchController.text}"',
            label: loc.consoleClearSearch,
            count: withoutSearch,
            apply: clearSearch,
          ),
        if (withAllPlatforms == 0 && withAllSeverities == 0 && withoutSearch == 0)
          (
            drops: loc.consoleResetFilters,
            label: loc.consoleResetFilters,
            count: mine.length,
            apply: () {
              showAllPlatforms();
              showAllSeverities();
              clearSearch();
            },
          ),
      ],
    );
  }

  void _copy(BuildContext context, String text) {
    // Local copy helper used by ErrorListItem.onCopy — same flow as
    // other features (clipboard + showCopiedToast).
    Clipboard.setData(ClipboardData(text: text));
    showCopiedToast(context);
  }
}