import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../components/feedback/empty_state_with_pulse.dart';
import '../../../../components/feedback/no_device_hint.dart';
import '../../../../components/misc/jump_to_latest_fab.dart';
import '../../../../core/routes/listen_while_shown.dart';
import '../../../../core/routes/page_hooks.dart';
import '../../../../core/theme/theme_provider.dart';
import '../../../../core/utils/app/reload_apps.dart';
import '../../../../core/utils/scroll/smooth_scroll_controller.dart';
import '../../../../core/utils/ui/toast_utils.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../../models/device_info.dart';
import '../../../../server/providers/server_providers.dart';
import '../../../benchmark/provider/benchmark_providers.dart';
import '../../../console/presentation/empty/no_match_state.dart';
import '../../../console/provider/console_providers.dart';
import '../../../display/provider/display_providers.dart';
import '../../../error_inspector/provider/error_providers.dart';
import '../../../network_inspector/provider/network_providers.dart';
import '../../../performance/provider/performance_providers.dart';
import '../../../state_inspector/provider/state_providers.dart';
import '../../../storage_viewer/provider/storage_providers.dart';
import '../../provider/all_events_provider.dart';
import '../detail/event_detail_panel.dart';
import '../event_row/event_row.dart';
import '../event_row/all_event_row.dart';
import '../fab/draggable_reload_fab.dart';
import '../header/filter_bar.dart';
import '../header/header_bar.dart';

/// Top-level All Events page. Composes:
///
/// - [Header] — title, search, sort, action group, server status pill
/// - [FilterBar] — per-type filter chips
/// - [EventRow] list — the streaming events
/// - [EventDetailPanel] — slides in when a row is selected
/// - [DraggableReloadFab] — draggable, glass FAB for reload / hot-restart
///
/// Owns the page-level state: scroll controller, selection, auto-scroll,
/// and the in-memory event cache populated from [filteredAllEventsProvider].
class AllEventsPage extends ConsumerStatefulWidget {
  const AllEventsPage({super.key});

  @override
  ConsumerState<AllEventsPage> createState() => _AllEventsPageState();
}

class _AllEventsPageState extends ConsumerState<AllEventsPage>
    with ListenWhileShown {
  final _scrollController = SmoothScrollController();
  final _selectedEventId = ValueNotifier<String?>(null);
  final _eventCount = ValueNotifier<int>(0);
  final _untrimmedCount = ValueNotifier<int>(0);
  final _search = TextEditingController();
  bool _autoScroll = true;
  bool _programmaticScroll = false;
  int _visibleCount = 0;
  final List<UnifiedEvent> _events = [];

  /// Pin of the currently-selected [UnifiedEvent]. Survives the
  /// `_events..clear()..addAll(next.items)` churn in the listener and
  /// survives the display-limit trim that drops older entries — so the
  /// detail panel never disappears just because a new entry arrived
  /// (Bug B) or because the user picked an older entry that's now
  /// outside the visible window.
  UnifiedEvent? _pinnedSelectedEvent;

  @override
  void initState() {
    super.initState();
    PageHooks.closeDetail['/all'] = () {
      if (_selectedEventId.value == null) return false;
      _selectedEventId.value = null;
      _pinnedSelectedEvent = null;
      return true;
    };
    _scrollController.addListener(_onScroll);
    listenWhileShown(
      filteredAllEventsProvider,
      (previous, next) {
        _events..clear()..addAll(next.items);
        _eventCount.value = next.items.length;
        _visibleCount = next.items.length;
        _untrimmedCount.value = next.total;
        // Keep `_pinnedSelectedEvent` in sync with the latest copy of
        // the selected entry — content (e.g. network body after a
        // start→complete merge) updates without dropping the user's
        // pinned tab/scroll position.
        //
        // Only refresh the pin when the refresh list still contains the
        // selected ID. If display-limit trimming removed the older entry,
        // `_findEvent` returns null and the previous pin stays — the
        // detail panel survives an out-of-window selection. The pin is
        // cleared only by explicit selection/reset paths (see
        // `_clearAll`, `_onSelectRow`, etc.).
        final selectedId = _selectedEventId.value;
        if (selectedId != null) {
          final updated = _findEvent(selectedId);
          if (updated != null) {
            _pinnedSelectedEvent = updated;
          }
        }
        setState(() {});
        if (_autoScroll) _autoScrollIfNeeded();
      },
    );
    listenWhileShown(allEventRowStyleProvider, _keepPlaceOnRestyle);
  }

  @override
  void dispose() {
    PageHooks.closeDetail.remove('/all');
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _selectedEventId.dispose();
    _eventCount.dispose();
    _untrimmedCount.dispose();
    _search.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    final atBottom = pos.atLatest;
    final distFromBottom = pos.fromLatest;

    if (!_autoScroll && atBottom) {
      _autoScroll = true;
      _visibleCount = _events.length;
      setState(() {});
      return;
    }

    if (_autoScroll && !_programmaticScroll && distFromBottom > 50.0) {
      _autoScroll = false;
      setState(() {});
      return;
    }

    if (!_autoScroll && _visibleCount < _events.length) {
      if (distFromBottom < pos.viewportDimension * 1.5) {
        _visibleCount = _events.length;
        setState(() {});
      }
    }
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
      _scrollController
          .animateTo(
        target,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      )
          .whenComplete(() {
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

  void _toggleAutoScroll() {
    if (_autoScroll) {
      _autoScroll = false;
      _programmaticScroll = false;
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(_scrollController.offset);
      }
    } else {
      _autoScroll = true;
      _visibleCount = _events.length;
      _autoScrollIfNeeded();
    }
    setState(() {});
  }

  /// Keeps the list in place when the rows change height. While it follows
  /// the newest event it stays on it; a picked event in view stays where it
  /// was; otherwise the list stays at the newest end if it was there, or
  /// keeps the event at its edge.
  void _keepPlaceOnRestyle(int? previous, int next) {
    if (previous == null || !_scrollController.hasClients) return;
    final pos = _scrollController.position;
    final was = allEventRowExtent(previous);
    final picked = _events.indexWhere((e) => e.id == _selectedEventId.value);
    final from = picked * was - pos.pixels;
    final keepPicked =
        picked >= 0 && from >= 0 && from + was <= pos.viewportDimension;
    final toLatest = _autoScroll || (!keepPicked && pos.atLatest);
    final anchor = keepPicked ? picked.toDouble() : pos.pixels / was;
    final inset = keepPicked ? from : 0.0;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final pos = _scrollController.position;
      pos.jumpTo(
        toLatest
            ? pos.maxScrollExtent
            : (anchor * allEventRowExtent(next) - inset)
                .clamp(0.0, pos.maxScrollExtent),
      );
    });
  }

  void _clearAll() {
    ref.read(consoleEntriesProvider.notifier).clear();
    ref.read(networkEntriesProvider.notifier).clear();
    ref.read(stateChangesProvider.notifier).clear();
    ref.read(storageEntriesProvider.notifier).clear();
    ref.read(displayEntriesProvider.notifier).clear();
    ref.read(asyncOperationEntriesProvider.notifier).clear();
    ref.read(errorEntriesProvider.notifier).clear();
    ref.read(performanceEntriesProvider.notifier).clear();
    ref.read(memoryLeakEntriesProvider.notifier).clear();
    ref.read(benchmarkEntriesProvider.notifier).clear();
    _selectedEventId.value = null;
    _pinnedSelectedEvent = null;
    _events.clear();
    _eventCount.value = 0;
    _untrimmedCount.value = 0;
    _visibleCount = 0;
    setState(() {});
  }

  bool _restarting = false;

  /// Restart the WebSocket server. Forces every connected SDK into its
  /// reconnect path — useful when the port changed, WiFi switched, or the
  /// machineId handshake needs to be verified from scratch.
  Future<void> _restartServer() async {
    if (_restarting) return;
    setState(() => _restarting = true);
    final ws = ref.read(wsServerProvider);
    final port = ws.isRunning ? ws.port : 9090;
    final hadDevices = ref.read(connectedDevicesProvider).length;

    try {
      if (ws.isRunning) {
        try {
          await ws.stop();
          // Tiny gap so devices see a clean disconnect and reset their
          // reconnect timer (otherwise they reconnect so fast the user can't
          // tell anything happened).
          await Future.delayed(const Duration(milliseconds: 600));
        } catch (e) {
          ref.read(serverStartErrorProvider.notifier).set((error: e, port: port));
          if (!mounted) return;
          showErrorToast(
            context,
            message: S.of(context).restartFailed,
            error: e.toString(),
          );
          return;
        }
      }
      ref.read(serverStartErrorProvider.notifier).set(null);

      try {
        await ws.start(port: port);
        ref.read(serverStartErrorProvider.notifier).set(null);

        // Toast: success. Wait one frame so connectedDevicesProvider picks
        // up any reconnects before we report the count.
        await Future.delayed(const Duration(milliseconds: 200));
        final reconnected = ref.read(connectedDevicesProvider).length;

        if (!mounted) return;
        if (hadDevices > 0 && reconnected == 0) {
          // Server up but no devices reconnected yet — informational.
          showInfoToast(
            context,
            message: S.of(context).serverRestarted,
            subtitle: S.of(context).waitingForReconnect(port),
          );
        } else if (reconnected > 0) {
          showSuccessToast(
            context,
            message: S.of(context).serverRestarted,
            subtitle: S.of(context).reconnectedCount(reconnected),
          );
        } else {
          showSuccessToast(
            context,
            message: S.of(context).serverRestarted,
            subtitle: S.of(context).listeningOnPort(port),
          );
        }
      } catch (e) {
        ref.read(serverStartErrorProvider.notifier).set((error: e, port: port));
        if (!mounted) return;
        // Surface the friendly error message when possible.
        final msg = e.toString();
        final friendly = msg.contains('Address already in use') ||
                msg.contains('errno = 48') ||
                msg.contains('errno = 98')
            ? S.of(context).portStillInUse(port)
            : S.of(context).couldNotRestart(port);
        showErrorToast(
          context,
          message: S.of(context).restartFailed,
          error: friendly,
        );
      }
    } finally {
      if (mounted) setState(() => _restarting = false);
    }
  }

  /// Reloads the selected device's app, or every connected one when none is
  /// selected — see [reloadApps]. Each SDK knows what reload means for it:
  /// Flutter reassembles, React Native reloads from Metro, Android
  /// recreates the activity.
  bool _reloading = false;

  void _reloadApp() {
    if (_reloading) return;
    setState(() => _reloading = true);
    try {
      reloadApps(context, ref);
    } finally {
      if (mounted) setState(() => _reloading = false);
    }
  }

  bool _hotRestarting = false;

  /// Hot restart — the heavier Flutter IDE action, sent as
  /// `server:hot_restart` so Flutter SDKs can branch into their heavy-weight
  /// handler (apps can register `onHotRestartRequest` to wipe state).
  void _hotRestartApp() {
    if (_hotRestarting) return;
    setState(() => _hotRestarting = true);
    try {
      reloadApps(context, ref, hotRestart: true);
    } finally {
      if (mounted) setState(() => _hotRestarting = false);
    }
  }

  UnifiedEvent? _findEvent(String? id) {
    if (id == null) return null;
    return _events.where((e) => e.id == id).firstOrNull;
  }

  @override
  Widget build(BuildContext context) {
    final devices = ref.watch(connectedDevicesProvider);
    final selectedId = ref.watch(selectedDeviceProvider);
    final selectedDevice =
        devices.where((d) => d.deviceId == selectedId).firstOrNull;
    final server = ref.watch(wsServerProvider);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final sortOrder = ref.watch(allEventsSortOrderProvider);

    // Pre-index devices by id so each EventRow can resolve its device
    // in O(1). Without this, every row did `devices.where(...)` which
    // was O(M) per row × N rows = O(N×M) per rebuild — visible jank
    // around 500+ events with several connected devices.
    final deviceById = <String, DeviceInfo>{
      for (final d in devices) d.deviceId: d,
    };

    return Stack(
      children: [
        Column(
          children: [
            // ── Header ──
            Header(
              eventCount: _eventCount,
              untrimmedCount: _untrimmedCount,
              searchController: _search,
              serverRunning: server.isRunning,
              port: server.isRunning ? server.port : 9090,
              deviceCount: devices.length,
              devices: devices,
              autoScroll: _autoScroll,
              onToggleAutoScroll: _toggleAutoScroll,
              onClear: _clearAll,
              restarting: _restarting,
              onReload: _restartServer,
              reloading: _reloading,
              hotRestarting: _hotRestarting,
              onReloadApp: _reloadApp,
              onHotRestart: _hotRestartApp,
            ),
            const FilterBar(),
            // ── Content ──
            Expanded(
              child: _events.isEmpty
                  ? _empty(devices.isEmpty)
                  : Stack(
                      children: [
                        Row(
                          children: [
                            // ── Event List ──
                            // List never rebuilds due to selection change.
                            Expanded(
                              child: ListView.custom(
                                controller: _scrollController,
                                reverse: sortOrder == SortOrder.newestFirst,
                                itemExtent: allEventRowExtent(
                                    ref.watch(allEventRowStyleProvider)),
                                childrenDelegate: SliverChildBuilderDelegate(
                                  (context, index) {
                                    if (index >= _events.length) {
                                      return const SizedBox.shrink();
                                    }
                                    final event = _events[index];
                                    final device = deviceById[event.deviceId];
                                    return RepaintBoundary(
                                      key: ValueKey(event.id),
                                      child: ValueListenableBuilder<String?>(
                                        valueListenable: _selectedEventId,
                                        builder: (context, selectedId, _) {
                                          final isSelected =
                                              selectedId == event.id;
                                          return AllEventRow(
                                            event: event,
                                            previous: index > 0
                                                ? _events[index - 1]
                                                : null,
                                            next: index + 1 < _events.length
                                                ? _events[index + 1]
                                                : null,
                                            olderAbove: sortOrder ==
                                                SortOrder.oldestFirst,
                                            isSelected: isSelected,
                                            platform: device?.platform,
                                            source: device == null
                                                ? null
                                                : '${device.appName} · ${device.deviceName}',
                                            onTap: () {
                                              final nextId =
                                                  isSelected ? null : event.id;
                                              _selectedEventId.value = nextId;
                                              _pinnedSelectedEvent =
                                                  nextId == null ? null : event;
                                              if (!isSelected && _autoScroll) {
                                                _autoScroll = false;
                                                _programmaticScroll = false;
                                                if (_scrollController
                                                    .hasClients) {
                                                  _scrollController.jumpTo(
                                                      _scrollController.offset);
                                                }
                                                setState(() {});
                                              }
                                            },
                                            onCopyTitle: () =>
                                                _copy(context, event.title),
                                          );
                                        },
                                      ),
                                    );
                                  },
                                  childCount: _visibleCount,
                                ),
                              ),
                            ),
                            // ── Detail Panel ──
                            // Only the detail panel listens to selection changes.
                            ValueListenableBuilder<String?>(
                              valueListenable: _selectedEventId,
                              builder: (context, selectedId, _) {
                                // Prefer the pinned event so the panel
                                // survives display-limit trims that drop
                                // older entries and survives the brief
                                // window during `_events..clear()` when
                                // `_findEvent` would return null.
                                final selectedEvent = _pinnedSelectedEvent ??
                                    (selectedId == null
                                        ? null
                                        : _findEvent(selectedId));
                                if (selectedEvent == null) {
                                  return const SizedBox.shrink();
                                }
                                return Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    VerticalDivider(
                                      width: 1,
                                      color: isDark
                                          ? Colors.white.withValues(alpha: 0.06)
                                          : Colors.black.withValues(alpha: 0.08),
                                    ),
                                    SizedBox(
                                      width: MediaQuery.of(context).size.width *
                                          0.45,
                                      child: EventDetailPanel(
                                        key: ValueKey(selectedEvent.id),
                                        event: selectedEvent,
                                        onClose: () {
                                          _selectedEventId.value = null;
                                          _pinnedSelectedEvent = null;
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
                          reversed: sortOrder == SortOrder.newestFirst,
                        ),
                      ],
                    ),
            ),
          ],
        ),
        // Draggable floating action button — sits on top of every panel
        // (header / filter bar / event list / detail panel / "jump to
        // latest" pill) so it's always reachable but never blocks data
        // because it lives at the screen edge by default and the user can
        // drag it anywhere within the viewport.
        DraggableReloadFab(
          // The devices a reload would hit, so the actions match them.
          devices: selectedDevice != null ? [selectedDevice] : devices,
          reloading: _reloading,
          hotRestarting: _hotRestarting,
          onReload: _reloadApp,
          onHotRestart: _hotRestartApp,
        ),
      ],
    );
  }

  /// No rows: the filters hide them, no device is picked, or none came.
  Widget _empty(bool noDevices) {
    final loc = S.of(context);
    final device = ref.watch(selectedDeviceProvider);
    final all = ref.watch(allEventsProvider);
    final mine = [
      for (final e in all)
        if (device == allDevicesValue || e.deviceId == device) e,
    ];
    if (mine.isEmpty) {
      if (device == null && all.isNotEmpty) return const NoDeviceHint();
      return EmptyStateWithPulse(
        icon: LucideIcons.layoutDashboard,
        title: noDevices ? loc.noDevicesConnected : loc.noEventsYet,
        subtitle: noDevices ? loc.startAppToSeeEvents : loc.eventsAppearHere,
      );
    }
    final types = ref.watch(allEventsFilterProvider);
    final errorsOnly = ref.watch(allEventsErrorsOnlyProvider);
    final query = ref.watch(allEventsSearchProvider).toLowerCase();
    bool typeOk(UnifiedEvent e) => types.contains(e.type);
    bool levelOk(UnifiedEvent e) => !errorsOnly || e.level == 'error';
    bool searchOk(UnifiedEvent e) =>
        query.isEmpty ||
        e.title.toLowerCase().contains(query) ||
        e.subtitle.toLowerCase().contains(query);
    final withAllTypes = mine.where((e) => levelOk(e) && searchOk(e)).length;
    final withAllLevels = mine.where((e) => typeOk(e) && searchOk(e)).length;
    final withoutSearch = mine.where((e) => typeOk(e) && levelOk(e)).length;
    void showAllTypes() =>
        ref.read(allEventsFilterProvider.notifier).set(EventType.values.toSet());
    void showAllLevels() =>
        ref.read(allEventsErrorsOnlyProvider.notifier).set(false);
    void clearSearch() {
      _search.clear();
      ref.read(allEventsSearchProvider.notifier).set('');
    }

    final hidden = [
      for (final t in EventType.values)
        if (!types.contains(t)) t.name.toUpperCase(),
    ];
    return NoMatchState(
      title: loc.eventsNoMatchTitle,
      subtitle: loc.eventsNoMatchSubtitle,
      fixes: [
        if (hidden.isNotEmpty && withAllTypes > 0)
          (
            drops: hidden.length <= 2
                ? hidden.join(' · ')
                : '${hidden.first} +${hidden.length - 1}',
            label: loc.eventsShowEveryType,
            count: withAllTypes,
            apply: showAllTypes,
          ),
        if (errorsOnly && withAllLevels > 0)
          (
            drops: loc.eventsErrorsOnly,
            label: loc.eventsShowEveryLevel,
            count: withAllLevels,
            apply: showAllLevels,
          ),
        if (query.isNotEmpty && withoutSearch > 0)
          (
            drops: '"${_search.text}"',
            label: loc.consoleClearSearch,
            count: withoutSearch,
            apply: clearSearch,
          ),
        if (withAllTypes == 0 && withAllLevels == 0 && withoutSearch == 0)
          (
            drops: loc.consoleResetFilters,
            label: loc.consoleResetFilters,
            count: mine.length,
            apply: () {
              showAllTypes();
              showAllLevels();
              clearSearch();
            },
          ),
      ],
    );
  }

  void _copy(BuildContext context, String text) {
    Clipboard.setData(ClipboardData(text: text));
    showCopiedToast(context);
  }
}