import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../components/feedback/empty_state_with_pulse.dart';
import '../../../../components/feedback/no_device_hint.dart';
import '../../../../components/inputs/focusable_tap.dart';
import '../../../../components/inputs/search_field.dart';
import '../../../../components/lists/follow_latest.dart';
import '../../../../components/misc/jump_to_latest_fab.dart';
import '../../../../components/viewers/json_viewer.dart';
import '../../../../core/routes/listen_while_shown.dart';
import '../../../../core/routes/page_hooks.dart';
import '../../../../core/theme/chrome_palette.dart';
import '../../../../core/theme/color_tokens.dart';
import '../../../../core/theme/theme_provider.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../../models/display/display_entry.dart';
import '../../../../server/providers/server_providers.dart';
import '../../../console/presentation/empty/no_match_state.dart';
import '../../../console/presentation/header/list_actions.dart';
import '../../../display/provider/display_providers.dart';
import '../../../settings/presentation/tips/page_guide_button.dart';

/// Async Ops Inspector.
///
/// Surfaces the `client:async:operation` events the SDK emits — saga
/// hops, async tasks, background jobs. Groups them by `sagaName` so
/// the user can see the full timeline of a single saga in one view;
/// operations outside a saga have no timeline.
class AsyncOpsPage extends ConsumerStatefulWidget {
  const AsyncOpsPage({super.key});

  @override
  ConsumerState<AsyncOpsPage> createState() => _AsyncOpsPageState();
}

class _AsyncOpsPageState extends ConsumerState<AsyncOpsPage>
    with ListenWhileShown, FollowLatest {
  static const _path = '/async';
  String? _selectedId;
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    listenWhileShown(filteredAsyncOpEntriesProvider, (_, _) => showNewest());
    PageHooks.closeDetail[_path] = () {
      if (_selectedId == null) return false;
      setState(() => _selectedId = null);
      return true;
    };
  }

  @override
  void dispose() {
    PageHooks.closeDetail.remove(_path);
    _search.dispose();
    super.dispose();
  }

  void _setSearch(String query) =>
      ref.read(asyncOpSearchProvider.notifier).set(query);

  @override
  Widget build(BuildContext context) {
    final entries = ref.watch(filteredAsyncOpEntriesProvider);
    final total = ref.watch(asyncOpTotalSeenProvider);
    final isTop = ref.watch(scrollDirectionProvider) == ScrollDirection.top;
    final selectedDevice = ref.watch(selectedDeviceProvider);
    final devices = {
      for (final d in ref.watch(connectedDevicesProvider)) d.deviceId: d,
    };
    final selected = _selectedId != null
        ? entries.where((e) => e.id == _selectedId).firstOrNull
        : null;

    if (_selectedId != null && selected == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _selectedId = null);
      });
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final saga = selected?.sagaName;

    return Column(
      children: [
        _Toolbar(
          count: entries.length,
          total: total,
          isDark: isDark,
          search: _search,
          onSearch: _setSearch,
          actions: ListActions(
            following: following,
            onToggleFollowing: toggleFollowing,
            clearTooltip: S.of(context).clearAll,
            onClear: () {
              ref.read(asyncOperationEntriesProvider.notifier).clear();
              setState(() => _selectedId = null);
            },
          ),
        ),
        Expanded(
          child: entries.isEmpty
              ? _empty(selectedDevice)
              : Stack(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          flex: selected != null ? 4 : 1,
                          child: followingList(
                            ListView.builder(
                              controller: listController,
                              reverse: isTop,
                              itemCount: entries.length,
                              itemExtent: 52,
                              itemBuilder: (context, index) {
                                final entry = entries[index];
                                final isSel = _selectedId == entry.id;
                                final device = devices[entry.deviceId];
                                return _AsyncOpRow(
                                  key: ValueKey(entry.id),
                                  entry: entry,
                                  isSelected: isSel,
                                  isDark: isDark,
                                  device: selectedDevice == allDevicesValue
                                      ? device?.deviceName ?? entry.deviceId
                                      : null,
                                  onTap: () {
                                    if (!isSel) holdStill();
                                    setState(
                                      () => _selectedId = isSel
                                          ? null
                                          : entry.id,
                                    );
                                  },
                                );
                              },
                            ),
                          ),
                        ),
                        if (selected != null) ...[
                          VerticalDivider(
                            width: 1,
                            color: isDark
                                ? Colors.white.withValues(alpha: 0.06)
                                : Colors.black.withValues(alpha: 0.08),
                          ),
                          Expanded(
                            flex: 6,
                            child: _AsyncOpDetail(
                              key: ValueKey(selected.id),
                              entry: selected,
                              sagaGroup: saga == null || saga.isEmpty
                                  ? const <AsyncOperationEntry>[]
                                  : [
                                      for (final e in ref.watch(
                                        deviceAsyncOpEntriesProvider,
                                      ))
                                        if (e.deviceId == selected.deviceId &&
                                            e.sagaName == saga)
                                          e,
                                    ],
                              isDark: isDark,
                              onClose: () =>
                                  setState(() => _selectedId = null),
                            ),
                          ),
                        ],
                      ],
                    ),
                    PositionedJumpToLatestFab(
                      scrollController: listController,
                      reversed: isTop,
                    ),
                  ],
                ),
        ),
      ],
    );
  }

  /// No rows: the search hides them, no device is picked, or none came.
  Widget _empty(String? selectedDevice) {
    final mine = ref.watch(deviceAsyncOpEntriesProvider);
    if (mine.isNotEmpty) {
      return NoMatchState(
        title: S.of(context).asyncNoMatchTitle,
        subtitle: S.of(context).asyncNoMatchSubtitle,
        fixes: [
          (
            drops: '"${_search.text}"',
            label: S.of(context).consoleClearSearch,
            count: mine.length,
            apply: () {
              _search.clear();
              _setSearch('');
            },
          ),
        ],
      );
    }
    if (selectedDevice == null &&
        ref.watch(asyncOperationEntriesProvider).isNotEmpty) {
      return const NoDeviceHint();
    }
    return EmptyStateWithPulse(
      icon: LucideIcons.workflow,
      title: S.of(context).asyncEmptyTitle,
      subtitle:
          S.of(context).asyncEmptySubtitle,
    );
  }
}

class _Toolbar extends StatelessWidget {
  final int count;
  final int total;
  final bool isDark;
  final TextEditingController search;
  final ValueChanged<String> onSearch;
  final Widget actions;

  const _Toolbar({
    required this.count,
    required this.total,
    required this.isDark,
    required this.search,
    required this.onSearch,
    required this.actions,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: isDark ? ColorTokens.darkBackground : Colors.white,
        border: Border(
          bottom: BorderSide(
            color: isDark
                ? Colors.white.withValues(alpha: 0.06)
                : Colors.black.withValues(alpha: 0.08),
          ),
        ),
      ),
      child: Row(
        children: [
          Icon(LucideIcons.workflow, size: 15, color: const Color(0xFF8B5CF6)),
          const SizedBox(width: 8),
          Text(
            S.of(context).asyncTitle,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: isDark ? Colors.white : Colors.black87,
            ),
          ),
          const PageGuideButton(route: '/async'),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: const Color(0xFF8B5CF6).withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              total > count ? '$count / $total' : '$count',
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: Color(0xFF8B5CF6),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 220),
                child: SearchField(
                  controller: search,
                  hintText: S.of(context).asyncSearchHint,
                  onChanged: onSearch,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          actions,
        ],
      ),
    );
  }
}

class _AsyncOpRow extends StatelessWidget {
  final AsyncOperationEntry entry;
  final bool isSelected;
  final bool isDark;

  /// The sending device's name, shown while every device is listed.
  final String? device;
  final VoidCallback onTap;

  const _AsyncOpRow({
    super.key,
    required this.entry,
    required this.isSelected,
    required this.isDark,
    required this.device,
    required this.onTap,
  });

  Color _statusColor() {
    switch (entry.status) {
      case AsyncOperationStatus.resolve:
        return const Color(0xFF10B981);
      case AsyncOperationStatus.reject:
        return const Color(0xFFEF4444);
      default:
        return const Color(0xFFFDAA5E);
    }
  }

  String _typeLabel() {
    switch (entry.operationType) {
      case AsyncOperationType.sagaTake:
        return 'take';
      case AsyncOperationType.sagaPut:
        return 'put';
      case AsyncOperationType.sagaCall:
        return 'call';
      case AsyncOperationType.sagaFork:
        return 'fork';
      case AsyncOperationType.sagaAll:
        return 'all';
      case AsyncOperationType.sagaRace:
        return 'race';
      case AsyncOperationType.sagaSelect:
        return 'select';
      case AsyncOperationType.sagaDelay:
        return 'delay';
      case AsyncOperationType.asyncTask:
        return 'async';
      case AsyncOperationType.backgroundJob:
        return 'job';
      default:
        return 'op';
    }
  }

  @override
  Widget build(BuildContext context) {
    final time = DateFormat('HH:mm:ss.SSS')
        .format(DateTime.fromMillisecondsSinceEpoch(entry.timestamp));
    final statusColor = _statusColor();
    return FocusableTap(
      onTap: onTap,
      radius: 0,
      child: Container(
        height: 52,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: isSelected
              ? (isDark
                  ? const Color(0xFF8B5CF6).withValues(alpha: 0.1)
                  : const Color(0xFF8B5CF6).withValues(alpha: 0.06))
              : null,
          border: Border(
            bottom: BorderSide(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.04)
                  : Colors.black.withValues(alpha: 0.04),
            ),
            left: isSelected
                ? const BorderSide(color: Color(0xFF8B5CF6), width: 2)
                : BorderSide.none,
          ),
        ),
        child: Row(
          children: [
            Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
              decoration: BoxDecoration(
                color: statusColor.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                _typeLabel(),
                style: chromeMono(
                  context,
                  size: 9,
                  color: statusColor,
                  weight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.description.isEmpty
                        ? S.of(context).asyncNoDescription
                        : entry.description,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: isDark
                          ? ColorTokens.lightBackground
                          : Colors.black87,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (entry.sagaName != null)
                    Text(
                      entry.sagaName!,
                      style: TextStyle(
                        fontSize: 10,
                        color: ColorTokens.mutedText(context),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
            if (device != null) ...[
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 140),
                child: Text(
                  device!,
                  style: TextStyle(fontSize: 10, color: ColorTokens.mutedText(context)),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
            ],
            if (entry.duration != null)
              Text(
                '${entry.duration}ms',
                style: chromeMono(
                  context,
                  size: 10,
                  color: statusColor,
                  weight: FontWeight.w600,
                ),
              ),
            const SizedBox(width: 8),
            Text(
              time,
              style: chromeMono(
                context,
                size: 10,
                color: ColorTokens.mutedText(context),
                weight: FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AsyncOpDetail extends StatelessWidget {
  final AsyncOperationEntry entry;
  final List<AsyncOperationEntry> sagaGroup;
  final bool isDark;
  final VoidCallback onClose;
  const _AsyncOpDetail({
    super.key,
    required this.entry,
    required this.sagaGroup,
    required this.isDark,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    final time = DateFormat('yyyy-MM-dd HH:mm:ss.SSS')
        .format(DateTime.fromMillisecondsSinceEpoch(entry.timestamp));
    return Container(
      color: isDark ? ColorTokens.darkSurface : ColorTokens.lightSurface,
      child: Column(
        children: [
          Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: isDark ? ColorTokens.darkBackground : Colors.white,
            ),
            child: Row(
              children: [
                Icon(LucideIcons.workflow,
                    size: 14, color: const Color(0xFF8B5CF6)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    entry.description.isEmpty
                        ? S.of(context).asyncNoDescription
                        : entry.description,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF8B5CF6),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  time,
                  style: chromeMono(
                    context,
                    size: 11,
                    color: ColorTokens.mutedText(context),
                    weight: FontWeight.w400,
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  icon: Icon(LucideIcons.x,
                      size: 14,
                      color: isDark ? Colors.grey[500] : Colors.grey[600]),
                  onPressed: onClose,
                  tooltip: S.of(context).close,
                  splashRadius: 14,
                  constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                  padding: EdgeInsets.zero,
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _MetaRow(label: S.of(context).asyncMetaType, value: entry.operationType.name),
                  _MetaRow(label: S.of(context).asyncMetaStatus, value: entry.status.name),
                  if (entry.sagaName != null)
                    _MetaRow(label: S.of(context).asyncMetaSaga, value: entry.sagaName!),
                  if (entry.duration != null)
                    _MetaRow(label: S.of(context).duration, value: '${entry.duration} ms'),
                  if (entry.error != null)
                    _MetaRow(label: S.of(context).error, value: entry.error!,
                        valueColor: const Color(0xFFEF4444)),
                  const SizedBox(height: 12),
                  if (entry.result != null) ...[
                    Text(
                      S.of(context).asyncResult,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: isDark
                            ? ColorTokens.lightBackground
                            : Colors.black87,
                      ),
                    ),
                    const SizedBox(height: 6),
                    JsonPrettyViewer(data: _normalize(entry.result)),
                    const SizedBox(height: 12),
                  ],
                  if (entry.metadata != null) ...[
                    Text(
                      S.of(context).metadata,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: isDark
                            ? ColorTokens.lightBackground
                            : Colors.black87,
                      ),
                    ),
                    const SizedBox(height: 6),
                    JsonPrettyViewer(data: _normalize(entry.metadata)),
                    const SizedBox(height: 12),
                  ],
                  if (sagaGroup.length > 1) ...[
                    Text(
                      S.of(context).asyncSagaTimeline(sagaGroup.length),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: isDark
                            ? ColorTokens.lightBackground
                            : Colors.black87,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ...sagaGroup.map((e) => _SagaRow(
                          entry: e,
                          highlight: e.id == entry.id,
                          isDark: isDark,
                        )),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Map<String, dynamic> _normalize(dynamic v) {
    if (v is Map<String, dynamic>) return v;
    if (v is Map) return v.cast<String, dynamic>();
    return {'value': v};
  }
}

class _MetaRow extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;
  const _MetaRow({
    required this.label,
    required this.value,
    this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 80,
            child: Text(
              label,
              style: TextStyle(fontSize: 11, color: ColorTokens.mutedText(context)),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: chromeMono(
                context,
                size: 11,
                color: valueColor ??
                    (isDark
                        ? ColorTokens.lightBackground
                        : Colors.black87),
                weight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SagaRow extends StatelessWidget {
  final AsyncOperationEntry entry;
  final bool highlight;
  final bool isDark;
  const _SagaRow({
    required this.entry,
    required this.highlight,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final t = DateFormat('HH:mm:ss.SSS')
        .format(DateTime.fromMillisecondsSinceEpoch(entry.timestamp));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      margin: const EdgeInsets.only(bottom: 4),
      decoration: BoxDecoration(
        color: highlight
            ? const Color(0xFF8B5CF6).withValues(alpha: 0.12)
            : (isDark
                ? Colors.white.withValues(alpha: 0.02)
                : Colors.black.withValues(alpha: 0.02)),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Row(
        children: [
          Text(
            entry.status.name,
            style: chromeMono(
              context,
              size: 10,
              color: entry.status == AsyncOperationStatus.resolve
                  ? const Color(0xFF10B981)
                  : entry.status == AsyncOperationStatus.reject
                      ? const Color(0xFFEF4444)
                      : const Color(0xFFFDAA5E),
              weight: FontWeight.w600,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              entry.description.isEmpty
                  ? entry.operationType.name
                  : entry.description,
              style: TextStyle(
                fontSize: 11,
                color: isDark
                    ? ColorTokens.lightBackground
                    : Colors.black87,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Text(
            t,
            style: chromeMono(
              context,
              size: 10,
              color: ColorTokens.mutedText(context),
              weight: FontWeight.w400,
            ),
          ),
        ],
      ),
    );
  }
}