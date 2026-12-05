import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/utils/scroll/smooth_scroll_controller.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../components/feedback/empty_state_with_pulse.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../provider/last_connected_providers.dart';
import '../detail/session_detail_panel.dart';
import '../header/toolbar.dart';
import '../session/session_files.dart';
import '../session/session_tile.dart';

class LastConnectedPage extends ConsumerStatefulWidget {
  const LastConnectedPage({super.key});

  @override
  ConsumerState<LastConnectedPage> createState() => _LastConnectedPageState();
}

class _LastConnectedPageState extends ConsumerState<LastConnectedPage> {
  String? _selectedSessionId;
  int _selectedTab = 0; // 0=all, 1=logs, 2=network, 3=state, 4=storage, 5=perf

  final _sessionScrollController = SmoothScrollController();
  final _allEventsScrollController = SmoothScrollController();
  final _logsScrollController = SmoothScrollController();
  final _networkScrollController = SmoothScrollController();
  final _stateScrollController = SmoothScrollController();
  final _storageScrollController = SmoothScrollController();
  final _performanceScrollController = SmoothScrollController();

  /// Reset every detail scroll controller to the top. The same controller
  /// instances are reused across different sessions — without this, switching
  /// sessions would leave the new panel scrolled to whatever offset the
  /// previous session was at.
  void _resetDetailScroll() {
    for (final c in [
      _allEventsScrollController,
      _logsScrollController,
      _networkScrollController,
      _stateScrollController,
      _storageScrollController,
      _performanceScrollController,
    ]) {
      if (c.hasClients) c.jumpTo(0);
    }
  }

  /// Shows session [id] from its first tab, scrolled to the top.
  void _open(String id) => setState(() {
    _selectedSessionId = id;
    _selectedTab = 0;
    _resetDetailScroll();
  });

  @override
  void dispose() {
    _sessionScrollController.dispose();
    _allEventsScrollController.dispose();
    _logsScrollController.dispose();
    _networkScrollController.dispose();
    _stateScrollController.dispose();
    _storageScrollController.dispose();
    _performanceScrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sessions = ref.watch(lastConnectedProvider);
    final theme = Theme.of(context);

    final selected =
        sessions.where((s) => s.id == _selectedSessionId).firstOrNull;

    return Column(
      children: [
        // Toolbar
        Toolbar(
          sessionCount: sessions.length,
          onImport: () async {
            final imported = await importSession(context, ref);
            if (imported != null && mounted) _open(imported.id);
          },
          onClearAll: () =>
              ref.read(lastConnectedProvider.notifier).clearAll(),
        ),
        const Divider(height: 1),
        Expanded(
          child: sessions.isEmpty
              ? EmptyStateWithPulse(
                  icon: LucideIcons.history,
                  title: S.of(context).historyEmptyTitle,
                  subtitle: S.of(context).historyEmptySubtitle,
                )
              : Row(
                  children: [
                    // Session list
                    SizedBox(
                      width: selected != null ? 260 : 360,
                      child: ListView.builder(
                        controller: _sessionScrollController,
                        itemCount: sessions.length,
                        itemBuilder: (context, index) {
                          // Newest first.
                          final session = sessions[sessions.length - 1 - index];
                          final isSelected = session.id == selected?.id;
                          return SessionTile(
                            session: session,
                            isSelected: isSelected,
                            onTap: () => isSelected
                                ? setState(() => _selectedSessionId = null)
                                : _open(session.id),
                            onExport: () => exportSession(context, ref, session),
                            onRemove: () => ref
                                .read(lastConnectedProvider.notifier)
                                .removeSession(session.id),
                          );
                        },
                      ),
                    ),
                    // Detail panel
                    if (selected != null) ...[
                      VerticalDivider(width: 1, color: theme.dividerColor),
                      Expanded(
                        child: SessionDetailPanel(
                          session: selected,
                          selectedTab: _selectedTab,
                          onTabChanged: (tab) =>
                              setState(() => _selectedTab = tab),
                          onClose: () => setState(() {
                            _selectedSessionId = null;
                            _resetDetailScroll();
                          }),
                          allEventsScrollController: _allEventsScrollController,
                          logsScrollController: _logsScrollController,
                          networkScrollController: _networkScrollController,
                          stateScrollController: _stateScrollController,
                          storageScrollController: _storageScrollController,
                          performanceScrollController:
                              _performanceScrollController,
                        ),
                      ),
                    ],
                  ],
                ),
        ),
      ],
    );
  }
}
