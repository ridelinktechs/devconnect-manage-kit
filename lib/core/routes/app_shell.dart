import 'dart:async';
import 'dart:io' show Platform;
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:window_manager/window_manager.dart';

import '../../components/feedback/app_update_pill.dart';
import '../../components/feedback/command_feedback.dart';
import '../../components/feedback/lib_update_tips.dart';
import '../../components/layout/device_bottom_bar.dart';
import '../../components/layout/sidebar.dart';
import '../../components/layout/unpaired_device_banner.dart';
import '../../l10n/generated/app_localizations.dart';
import '../constants/ws_constants.dart';
import '../providers/tab_visibility_provider.dart';
import '../theme/color_tokens.dart';
import '../theme/theme_provider.dart';
import '../utils/app/reload_apps.dart';
import '../utils/ui/toast_utils.dart';
import 'page_hooks.dart';
import 'palette/command_palette.dart';
import '../../features/benchmark/provider/benchmark_providers.dart';
import '../../features/custom_commands/provider/custom_commands_providers.dart';
import '../../features/performance/provider/performance_providers.dart';
import '../../features/breakpoints/provider/breakpoint_providers.dart';
import '../../features/last_connected/provider/last_connected_providers.dart';
import '../../features/network_inspector/provider/network_providers.dart';
import '../../features/round/provider/round_providers.dart';
import '../../server/providers/server_providers.dart';
import '../../server/ws_message_handler.dart';

/// Breakpoint below which sidebar auto-collapses
const _collapseBreakpoint = 920.0;

/// Commands whose page shows the app's answer itself, so a refusal of one
/// isn't toasted twice.
const _answeredOnPage = {
  WsMessageTypes.serverMockRulesInstall,
  WsMessageTypes.serverBreakpointsUpdate,
  WsMessageTypes.serverBreakpointResume,
  WsMessageTypes.serverNetworkReplay,
  WsMessageTypes.serverDatabaseQuery,
  WsMessageTypes.serverLayoutCapture,
  WsMessageTypes.serverCustomCommand,
  WsMessageTypes.serverReduxDispatch,
  WsMessageTypes.serverStateRestore,
  WsMessageTypes.serverStorageWrite,
  WsMessageTypes.serverStorageDelete,
  WsMessageTypes.serverStorageClear,
};

class AppShell extends ConsumerStatefulWidget {
  final String currentPath;
  final Widget child;

  const AppShell({
    super.key,
    required this.currentPath,
    required this.child,
  });

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  /// Whether the window was narrower than [_collapseBreakpoint] at the last
  /// layout, and whether the sidebar folded itself then: it folds once when
  /// the window narrows past the breakpoint and unfolds when it widens
  /// again, never undoing a fold or unfold done by hand.
  bool? _narrow;
  bool _autoCollapsed = false;

  // ⌘R / ⇧⌘R reload the app(s) — through HardwareKeyboard rather than
  // Shortcuts so they fire whatever has focus, even when nothing does.
  StreamSubscription<CommandRejection>? _rejections;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
    _rejections = ref
        .read(wsMessageHandlerProvider)
        .onCommandRejected
        .listen(_onRejected);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    _rejections?.cancel();
    super.dispose();
  }

  /// Toasts a refusal no page shows, e.g. of a reload or a deep link.
  void _onRejected(CommandRejection r) {
    if (!mounted || _answeredOnPage.contains(r.command)) return;
    // The iOS SDK answers this when no store matches: nothing failed.
    if (r.command == WsMessageTypes.serverStorageRequestAll &&
        r.reason == 'no_handler') {
      return;
    }
    final device = ref
        .read(connectedDevicesProvider)
        .where((d) => d.deviceId == r.deviceId)
        .firstOrNull;
    final loc = S.of(context);
    final who = device?.deviceName ?? r.deviceId;
    showErrorToast(
      context,
      message: r.command.startsWith('server:')
          ? loc.shellDeviceRefusedCommand(
              r.command.substring(7).replaceAll(RegExp('[:_]'), ' '),
              who,
            )
          : loc.shellDeviceRefusedGeneric(who),
      error: rejectionText(loc, r.reason),
    );
  }

  bool _onKey(KeyEvent event) {
    for (final hotRestart in const [false, true]) {
      if (isReloadShortcut(event, hotRestart: hotRestart)) {
        reloadApps(context, ref, hotRestart: hotRestart);
        return true;
      }
    }
    return false;
  }

  static const _digits = [
    LogicalKeyboardKey.digit1,
    LogicalKeyboardKey.digit2,
    LogicalKeyboardKey.digit3,
    LogicalKeyboardKey.digit4,
    LogicalKeyboardKey.digit5,
    LogicalKeyboardKey.digit6,
    LogicalKeyboardKey.digit7,
    LogicalKeyboardKey.digit8,
    LogicalKeyboardKey.digit9,
  ];

  /// ⌘1–9 (Ctrl off macOS) open the nth page shown in the sidebar, ⌘K the
  /// command palette, ⌘F focuses the page's search and Esc closes its
  /// detail. Keys come here
  /// through the focus tree, after whatever has focus (a JSON viewer's own
  /// ⌘F, the layout canvas's ⌘1 and ⌘2) had its turn.
  KeyEventResult _onShellKey(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    final command = Platform.isMacOS
        ? keys.isMetaPressed
        : keys.isControlPressed;
    final key = event.logicalKey;
    var handled = false;
    if (command && !keys.isAltPressed && !keys.isShiftPressed) {
      final n = _digits.indexOf(key);
      if (n >= 0 &&
          !(PageHooks.ownKeys[widget.currentPath]?.contains(key) ?? false)) {
        final shown = shownSidebarIndexes(ref.read(tabVisibilityProvider));
        if (n < shown.length) {
          context.go(sidebarItems[shown[n]].routePath);
          handled = true;
        }
      } else if (key == LogicalKeyboardKey.keyK) {
        showCommandPalette(context, ref, widget.currentPath);
        handled = true;
      } else if (key == LogicalKeyboardKey.keyF) {
        final search = PageHooks.searchFields[widget.currentPath]?.first;
        search?.requestFocus();
        handled = search != null;
      }
    } else if (key == LogicalKeyboardKey.escape && !command) {
      handled = _closeDetail();
    }
    return handled ? KeyEventResult.handled : KeyEventResult.ignored;
  }

  /// Closes the current page's detail panel; false when none is open.
  bool _closeDetail() {
    if (PageHooks.closeDetail[widget.currentPath] case final close?) {
      return close();
    }
    // The Network page keeps its selection in a provider, without a hook.
    if (widget.currentPath != '/network' ||
        ref.read(selectedNetworkIdProvider) == null) {
      return false;
    }
    ref.read(selectedNetworkIdProvider.notifier).set(null);
    return true;
  }

  int get _selectedIndex {
    for (int i = 0; i < sidebarItems.length; i++) {
      if (sidebarItems[i].routePath == widget.currentPath) return i;
    }
    return 0;
  }

  @override
  Widget build(BuildContext context) {
    // Initialize the last connected provider so disconnect listeners are active
    ref.watch(lastConnectedProvider);
    // Auto-select device when exactly one is connected
    ref.watch(autoSelectDeviceProvider);
    // Eagerly init subscriptions so data is captured from app start
    // (these use broadcast streams — messages are lost without a listener)
    ref.watch(benchmarkEntriesProvider);
    ref.watch(performanceEntriesProvider);
    ref.watch(memoryLeakEntriesProvider);
    // The app announces its commands right after the handshake.
    ref.watch(customCommandsProvider);
    // Listened, not watched: frames would rebuild the shell.
    ref.listen(graphqlEntriesProvider, (_, _) {});
    ref.listen(websocketEntriesProvider, (_, _) {});
    ref.listen(grpcEntriesProvider, (_, _) {});
    ref.listen(mockAuditEntriesProvider, (_, _) {});
    ref.listen(breakpointHitsProvider, (_, _) {});
    ref.listen(breakpointSyncProvider, (_, _) {});
    final isCollapsed = ref.watch(sidebarCollapsedProvider);
    if (!isCollapsed) _autoCollapsed = false;

    return FocusScope(
      autofocus: true,
      onKeyEvent: _onShellKey,
      child: Scaffold(
      body: LayoutBuilder(
        builder: (context, constraints) {
          final narrow = constraints.maxWidth < _collapseBreakpoint;
          if (narrow != _narrow) {
            _narrow = narrow;
            final fold = narrow && !isCollapsed;
            if (fold || (!narrow && _autoCollapsed && isCollapsed)) {
              _autoCollapsed = fold;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) {
                  ref.read(sidebarCollapsedProvider.notifier).set(fold);
                }
              });
            }
          }

          final enabledTabs = ref.watch(tabVisibilityProvider);
          final isLocked = !isTabEnabled(enabledTabs, widget.currentPath);

          return Stack(
            children: [
              Row(
                children: [
                  Sidebar(
                    selectedIndex: _selectedIndex,
                    onItemSelected: (index) {
                      context.go(sidebarItems[index].routePath);
                    },
                  ),
                  Expanded(
                    child: Column(
                      children: [
                        SizedBox(height: Platform.isMacOS ? 64 : Platform.isWindows || Platform.isLinux ? 32 : 0),
                        const UnpairedDeviceBanner(),
                        Expanded(
                          child: IndexedStack(
                            index: isLocked ? 1 : 0,
                            sizing: StackFit.expand,
                            children: [
                              TickerMode(
                                enabled: !isLocked,
                                child: widget.child,
                              ),
                              const _LockedTabOverlay(),
                            ],
                          ),
                        ),
                        const DeviceBottomBar(),
                      ],
                    ),
                  ),
                ],
              ),
              // Draggable title bar (desktop)
              if (Platform.isMacOS || Platform.isWindows || Platform.isLinux)
                Positioned(
                  top: 0,
                  left: isCollapsed ? 36 : 68,
                  right: 0,
                  height: Platform.isMacOS ? 64 : 32,
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onPanStart: (_) => windowManager.startDragging(),
                    onDoubleTap: () async {
                      if (await windowManager.isMaximized()) {
                        windowManager.unmaximize();
                      } else {
                        windowManager.maximize();
                      }
                    },
                  ),
                ),
              // ── App version pill (anchored to title bar, top-LEFT) ──
              // macOS traffic lights occupy the leftmost ~78px; we
              // start the pill at `left: 84` to stay clear of them
              // and the drag area. On Windows / Linux the pill starts
              // at the very edge since there's no system chrome to
              // dodge.
              Positioned(
                top: Platform.isMacOS ? 20 : 4,
                left: Platform.isMacOS ? 84 : 8,
                child: const AppUpdatePill(),
              ),
              // ── Update tips pill (anchored to OS title bar, top-right) ──
              // Sits in the title-bar strip so it stays above every
              // page's toolbar and never overlaps page content.
              // macOS traffic lights live in the top-left ~80px so
              // right: 14 here is safely clear of them.
              Positioned(
                top: Platform.isMacOS ? 20 : 6,
                right: 14,
                child: const LibUpdateTips(),
              ),
            ],
          );
        },
      ),
      ),
    );
  }
}

class _LockedTabOverlay extends StatelessWidget {
  const _LockedTabOverlay();

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: Container(
          color: isDark
              ? Colors.black.withValues(alpha: 0.6)
              : Colors.white.withValues(alpha: 0.7),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.06)
                        : Colors.black.withValues(alpha: 0.04),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: isDark
                          ? Colors.white.withValues(alpha: 0.1)
                          : Colors.black.withValues(alpha: 0.08),
                    ),
                  ),
                  child: Icon(
                    LucideIcons.lock,
                    size: 28,
                    color: isDark ? Colors.white38 : Colors.black26,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  S.of(context).shellTabDisabled,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: isDark ? Colors.white54 : ColorTokens.mutedTextLight,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  S.of(context).shellTabDisabledHint,
                  style: TextStyle(
                    fontSize: 12,
                    color: ColorTokens.mutedText(context),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
