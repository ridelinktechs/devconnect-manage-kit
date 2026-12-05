import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' as rendering;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../components/feedback/empty_state_with_pulse.dart';
import '../../../../components/feedback/no_device_hint.dart';
import '../../../../components/lists/stable_list_view.dart';
import '../../../../components/lists/read_row.dart';
import '../../../../components/misc/jump_to_latest_fab.dart';
import '../../../../core/routes/listen_while_shown.dart';
import '../../../../core/routes/page_hooks.dart';
import '../../../../core/theme/theme_provider.dart';
import '../../../../core/utils/scroll/smooth_scroll_controller.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../../models/log/log_entry.dart';
import '../../../../server/providers/server_providers.dart';
import '../../provider/console_providers.dart';
import '../detail/detail_panel.dart';
import '../empty/no_match_state.dart';
import '../event_row/log_entry_content.dart';
import '../header/toolbar.dart';

/// ═══════════════════════════════════════════════════════════════════
/// Console Page — streaming log entries with optional right-pane
/// detail panel. Composes [Toolbar] (top) + a `StableListView` of
/// [LogEntryContent] rows inside a `JumpToLatestFab`-decorated
/// Stack.
/// ═══════════════════════════════════════════════════════════════════

class ConsolePage extends ConsumerStatefulWidget {
  const ConsolePage({super.key});

  @override
  ConsumerState<ConsolePage> createState() => _ConsolePageState();
}

class _ConsolePageState extends ConsumerState<ConsolePage>
    with ListenWhileShown {
  final _scrollController = SmoothScrollController();
  final _selectedId = ValueNotifier<String?>(null);
  final _entryCount = ValueNotifier<int>(0);
  bool _autoScroll = true;
  bool _programmaticScroll = false;
  int _visibleCount = 0;
  int _generation = 0;
  final List<LogEntry> _entries = [];

  /// Every log of each row standing for a run of identical logs.
  Map<String, List<LogEntry>> _runs = const {};

  /// Rows that arrived with the latest update, so they rise in.
  Set<String> _fresh = const {};
  bool _primed = false;

  /// Whether the user is scrolling the list (wheel, drag or trackpad).
  bool _userScrolling = false;

  /// The search box's text, kept in step with [consoleSearchProvider].
  late final _search = TextEditingController(
    text: ref.read(consoleSearchProvider),
  );

  @override
  void initState() {
    super.initState();
    PageHooks.closeDetail['/console'] = () {
      if (_selectedId.value == null) return false;
      _selectedId.value = null;
      return true;
    };
    _scrollController.addListener(_onScroll);
    // Mirror the network_inspector listener pattern: always bump
    // `_generation` on every provider change. The earlier incremental
    // vs full-replace split skipped the bump on the append path, so
    // `StableListView.shouldRebuild` returned false and new entries
    // were never materialised in the viewport even though
    // `_visibleCount` had grown.
    listenWhileShown(
      groupedConsoleEntriesProvider,
      (previous, next) {
        final appended = _primed &&
            next.entries.length > _entries.length &&
            (_entries.isEmpty ||
                next.entries[_entries.length - 1].id == _entries.last.id);
        _fresh = appended
            ? {for (final e in next.entries.skip(_entries.length)) e.id}
            : const {};
        _primed = true;
        final extent = consoleRowExtent(ref.read(consoleRowStyleProvider));
        final read = _autoScroll
            ? null
            : readRowOf(
                _scrollController,
                extent: extent,
                count: _entries.length,
                idAt: (i) => _entries[i].id,
              );
        _entries..clear()..addAll(next.entries);
        keepReadRow(
          _scrollController,
          read,
          extent: extent,
          indexOf: (id) => _entries.indexWhere((e) => e.id == id),
        );
        _runs = next.runs;
        _entryCount.value = _entries.length;
        _visibleCount = _entries.length;
        _generation++;
        setState(() {});
        if (_autoScroll) _autoScrollIfNeeded();
        _showRevealed();
      },
    );
    listenWhileShown(revealProvider, (_, next) {
      if (next == null || next.path != '/console') return;
      _revealed = next.id;
      // Providers can't change while the tree builds, which this may.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(revealProvider.notifier).done();
        if (_showRevealed()) return;
        // Hidden by the filters: show every level, drop the search.
        _search.clear();
        ref.read(consoleSearchProvider.notifier).set('');
        ref.read(consoleFilterProvider.notifier).set(LogLevel.values.toSet());
      });
    });
  }

  /// The log the palette or an error asked for, until it's listed.
  String? _revealed;

  /// Selects [_revealed] and scrolls to it once it's listed (a repeated
  /// log as its run); true when nothing is left to show.
  bool _showRevealed() {
    final id = _revealed;
    if (id == null) return true;
    final i = _entries.indexWhere(
      (e) => e.id == id || (_runs[e.id]?.any((l) => l.id == id) ?? false),
    );
    if (i < 0) return false;
    _revealed = null;
    _selectedId.value = _entries[i].id;
    _autoScroll = false;
    _programmaticScroll = false;
    _visibleCount = _entries.length;
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      _scrollController.jumpTo(
        _scrollController.position.centering(
          i,
          consoleRowExtent(ref.read(consoleRowStyleProvider)),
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
  /// still easing to a new log; it resumes once they come to rest at the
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

  LogEntry? _findEntry(String? id) {
    if (id == null) return null;
    return _entries.where((e) => e.id == id).firstOrNull;
  }

  /// What the no-match state offers: show every level, clear the search,
  /// or both when neither alone brings a log back.
  List<NoMatchFix> _fixes(WidgetRef ref, List<LogEntry> logs) {
    final s = S.of(context);
    final levels = ref.watch(consoleFilterProvider);
    final query = ref.watch(consoleSearchProvider);
    final hidden = [
      for (final l in LogLevel.values)
        if (!levels.contains(l)) l.name.toUpperCase(),
    ];
    final withAllLevels = ref
        .watch(consoleLevelCountsProvider)
        .values
        .fold(0, (sum, n) => sum + n);
    final withoutSearch = logs.where((e) => levels.contains(e.level)).length;
    void showAllLevels() =>
        ref.read(consoleFilterProvider.notifier).set(LogLevel.values.toSet());
    void clearSearch() {
      _search.clear();
      ref.read(consoleSearchProvider.notifier).set('');
    }

    final dropsLevels = hidden.length <= 2
        ? hidden.join(' · ')
        : '${hidden.first} +${hidden.length - 1}';
    return [
      if (hidden.isNotEmpty && withAllLevels > 0)
        (
          drops: dropsLevels,
          label: s.consoleShowAllLevels,
          count: withAllLevels,
          apply: showAllLevels,
        ),
      if (query.isNotEmpty && withoutSearch > 0)
        (
          drops: '"$query"',
          label: s.consoleClearSearch,
          count: withoutSearch,
          apply: clearSearch,
        ),
      if (withAllLevels == 0 && withoutSearch == 0)
        (
          drops: [
            if (hidden.isNotEmpty) dropsLevels,
            if (query.isNotEmpty) '"$query"',
          ].join(' · '),
          label: s.consoleResetFilters,
          count: logs.length,
          apply: () {
            showAllLevels();
            clearSearch();
          },
        ),
    ];
  }

  @override
  void dispose() {
    PageHooks.closeDetail.remove('/console');
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _selectedId.dispose();
    _entryCount.dispose();
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scrollDir = ref.watch(scrollDirectionProvider);
    final isReversed = scrollDir == ScrollDirection.top;
    final rowExtent = consoleRowExtent(ref.watch(consoleRowStyleProvider));
    final namesSource = ref.watch(namesSourceProvider);

    return Column(
      children: [
        Toolbar(
          entryCount: _entryCount,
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
          onClear: () {
            ref.read(consoleEntriesProvider.notifier).clear();
            _selectedId.value = null;
            _entries.clear();
            _entryCount.value = 0;
            _visibleCount = 0;
            setState(() {});
          },
        ),
        const Divider(height: 1),
        Expanded(
          child: _entries.isEmpty
              ? Consumer(
                  builder: (context, ref, _) {
                    final logs = ref.watch(consoleDeviceEntriesProvider);
                    if (logs.isEmpty &&
                        ref.watch(selectedDeviceProvider) == null &&
                        ref.watch(consoleEntriesProvider).isNotEmpty) {
                      return const NoDeviceHint();
                    }
                    if (logs.isEmpty) {
                      return EmptyStateWithPulse(
                        icon: LucideIcons.terminal,
                        title: S.of(context).noLogsYet,
                        subtitle: S.of(context).connectDeviceToSeeLogs,
                      );
                    }
                    return NoMatchState(fixes: _fixes(ref, logs));
                  },
                )
              : Stack(
                  children: [
                    Row(
                      children: [
                        // ── List panel ──
                        // The list never rebuilds due to selection change.
                        Expanded(
                          child: NotificationListener<UserScrollNotification>(
                            onNotification: _onUserScroll,
                            child: StableListView<LogEntry>(
                            controller: _scrollController,
                            reverse: isReversed,
                            generation: _generation,
                            childCount: _visibleCount,
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            itemPadding: const EdgeInsets.symmetric(
                              horizontal: 10,
                            ),
                            entries: _entries,
                            itemExtent: rowExtent,
                            idOf: (e) => e.id,
                            selectedId: _selectedId,
                            onSelect: (entry) {
                              final wasSelected = _selectedId.value == entry.id;
                              _selectedId.value = wasSelected ? null : entry.id;
                              if (!wasSelected && _autoScroll) {
                                _autoScroll = false;
                                _programmaticScroll = false;
                                if (_scrollController.hasClients) {
                                  _scrollController.jumpTo(_scrollController.offset);
                                }
                                setState(() {});
                              }
                            },
                            contentBuilder: (context, entry) {
                              final devices = ref.read(connectedDevicesProvider);
                              final device = namesSource
                                  ? devices.where((d) => d.deviceId == entry.deviceId).firstOrNull
                                  : null;
                              return LogEntryContent(
                                entry: entry,
                                platform: device?.platform,
                                source: device == null
                                    ? null
                                    : '${device.appName} · ${device.deviceName}',
                                run: _runs[entry.id] ?? const [],
                                fresh: _fresh.contains(entry.id),
                                selection: _selectedId,
                              );
                            },
                          ),
                          ),
                        ),
                        // ── Detail panel ──
                        // Only the detail panel listens to _selectedId changes,
                        // preventing list layout from shifting on selection.
                        ValueListenableBuilder<String?>(
                          valueListenable: _selectedId,
                          builder: (context, selectedIdValue, _) {
                            final selected = _findEntry(selectedIdValue);
                            if (selected == null) return const SizedBox.shrink();
                            return Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                VerticalDivider(
                                  width: 1,
                                  color: theme.dividerColor,
                                ),
                                SizedBox(
                                  width: MediaQuery.of(context).size.width * 0.35,
                                  child: LogDetailPanel(
                                    key: ValueKey(selected.id),
                                    entry: selected,
                                    occurrences: _runs[selected.id] ?? const [],
                                    source: namesSource
                                        ? ref
                                            .read(connectedDevicesProvider)
                                            .where((d) => d.deviceId == selected.deviceId)
                                            .map((d) => '${d.appName} · ${d.deviceName}')
                                            .firstOrNull
                                        : null,
                                    onClose: () => _selectedId.value = null,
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
}