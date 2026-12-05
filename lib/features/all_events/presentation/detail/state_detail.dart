import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../components/feedback/empty_state.dart';
import '../../../../components/layout/segmented_tab_bar.dart';
import '../../../../components/viewers/json_viewer.dart';
import '../../../../core/theme/chrome_palette.dart';
import '../../../../core/theme/theme_provider.dart';
import '../../../../core/utils/scroll/smooth_scroll_controller.dart';
import '../../../../core/utils/ui/toast_utils.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../../models/state/state_change.dart';
import '../../../console/presentation/event_row/log_message_spans.dart';
import '../../../mock_server/presentation/shared/mock_look.dart';
import '../../../state_inspector/presentation/event_row/state_change_spans.dart';
import '../../../state_inspector/presentation/shared/manager_look.dart';
import '../event_row/event_kind_look.dart';
import '../shared/body_view.dart';
import '../shared/copy_button.dart';
import 'diff_row.dart';

/// Right-pane detail for state-change events. Three tabs:
///
/// - **Diff** — list of [DiffRow]s showing each field-level change.
/// - **Previous** — full state body before the change.
/// - **Next** — full state body after the change.
class StateDetail extends ConsumerStatefulWidget {
  final StateChange entry;
  final ValueChanged<int>? onTabChanged;
  final ValueChanged<bool>? onJsonModeChanged;

  const StateDetail({
    super.key,
    required this.entry,
    this.onTabChanged,
    this.onJsonModeChanged,
  });

  @override
  ConsumerState<StateDetail> createState() => _StateDetailState();
}

class _StateDetailState extends ConsumerState<StateDetail>
    with TickerProviderStateMixin {
  late TabController _tabController;
  final _diffScrollController = SmoothScrollController();

  @override
  void initState() {
    super.initState();
    _tabController = _makeController();
    _tabController.addListener(_onTabIndexChange);
  }

  TabController _makeController([int initialIndex = 0]) {
    return TabController(
      length: 3,
      vsync: this,
      animationDuration: ref.read(tabAnimationProvider),
      initialIndex: initialIndex,
    );
  }

  void _onTabIndexChange() {
    if (!_tabController.indexIsChanging) {
      widget.onTabChanged?.call(_tabController.index);
    }
  }

  void _rebuildController() {
    final oldIndex = _tabController.index;
    _tabController.removeListener(_onTabIndexChange);
    _tabController.dispose();
    _tabController = _makeController(oldIndex);
    _tabController.addListener(_onTabIndexChange);
    setState(() {});
  }

  @override
  void dispose() {
    _tabController.removeListener(_onTabIndexChange);
    _tabController.dispose();
    _diffScrollController.dispose();
    super.dispose();
  }

  StateChange get entry => widget.entry;

  @override
  Widget build(BuildContext context) {
    final p = ChromePalette.of(context);
    final loc = S.of(context);
    final look = ManagerLook.of(entry.stateManagerType, loc);
    final lookInk = look.ink(p.isDark);
    ref.listen(tabAnimationProvider, (prev, next) {
      if (prev != next) _rebuildController();
    });
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              Tooltip(
                message: entry.stateManagerType,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(look.icon, size: 14, color: lookInk),
                    const SizedBox(width: 6),
                    Text(
                      look.label,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: lookInk,
                      ),
                    ),
                    if (look.store case final store?) ...[
                      const SizedBox(width: 6),
                      Text(
                        store,
                        style: chromeMono(context, size: 12, color: p.textMuted),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: SelectableText.rich(
                  TextSpan(
                    children: entry.actionName.isEmpty
                        ? [
                            TextSpan(
                              text: loc.stateNoActionName,
                              style: TextStyle(color: p.textMuted),
                            ),
                          ]
                        : actionSpans(
                            entry.actionName,
                            LogInk.of(
                              isDark: p.isDark,
                              muted: p.textMuted,
                              error: mockDanger(p.isDark),
                            ),
                            changeSignsOf(p),
                          ),
                  ),
                  maxLines: 1,
                  style: chromeMono(
                    context,
                    size: 12.5,
                    color: p.text,
                    weight: FontWeight.w600,
                  ),
                ),
              ),
              CopyButton(
                tooltip: S.of(context).eventsCopyAction,
                onTap: () => _copyText(
                  context,
                  entry.actionName,
                  S.of(context).eventsActionCopied,
                ),
              ),
            ],
          ),
        ),
        SegmentedTabBar(
          controller: _tabController,
          tabs: [
            SegmentedTab(
              icon: LucideIcons.fileDiff,
              label: loc.diff,
              count: entry.diff.length,
            ),
            SegmentedTab(
              icon: LucideIcons.fileClock,
              label: loc.eventsTabPrevious,
            ),
            SegmentedTab(
              icon: LucideIcons.fileCheck,
              label: loc.eventsTabNext,
            ),
          ],
        ),
        Expanded(
          child: TabBarView(
            controller: _tabController,
            children: [
              LazyTab(
                controller: _tabController,
                index: 0,
                builder: (_) => entry.diff.isEmpty
                    ? EmptyState(
                        icon: LucideIcons.gitCompare, title: S.of(context).eventsNoDiff)
                    : ListView.builder(
                        controller: _diffScrollController,
                        padding: const EdgeInsets.all(12),
                        itemCount: entry.diff.length,
                        itemBuilder: (context, index) =>
                            DiffRow(diff: entry.diff[index]),
                      ),
              ),
              LazyTab(
                controller: _tabController,
                index: 1,
                builder: (_) => entry.previousState.isEmpty
                    ? EmptyState(
                        icon: LucideIcons.layers,
                        title: S.of(context).eventsNoPreviousState)
                    : BodyView(
                        body: entry.previousState,
                        label: S.of(context).eventsPreviousState,
                        deviceId: entry.deviceId,
                        onJsonModeChanged: widget.onJsonModeChanged,
                      ),
              ),
              LazyTab(
                controller: _tabController,
                index: 2,
                builder: (_) => entry.nextState.isEmpty
                    ? EmptyState(
                        icon: LucideIcons.layers,
                        title: S.of(context).eventsNoNextState)
                    : BodyView(
                        body: entry.nextState,
                        label: S.of(context).eventsNextState,
                        deviceId: entry.deviceId,
                        onJsonModeChanged: widget.onJsonModeChanged,
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

void _copyText(BuildContext context, String text, String label) {
  Clipboard.setData(ClipboardData(text: text));
  showCopiedToast(context, label: label);
}