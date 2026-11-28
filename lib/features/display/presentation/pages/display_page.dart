import 'dart:convert';
import 'dart:typed_data';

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
import '../../../settings/presentation/tips/page_guide_button.dart';
import '../../provider/display_providers.dart';

/// Display Inspector.
///
/// Shows the stream of `client:display` events the SDK emits — typically
/// widget inspector snapshots, layout dumps, image previews. The model
/// (DisplayEntry) carries an optional `preview` (a short summary string)
/// and an optional `image` (base64 PNG). We render each entry as a
/// row + a drawer with the full JSON `value` and (when present) the
/// image preview.
class DisplayPage extends ConsumerStatefulWidget {
  const DisplayPage({super.key});

  @override
  ConsumerState<DisplayPage> createState() => _DisplayPageState();
}

class _DisplayPageState extends ConsumerState<DisplayPage>
    with ListenWhileShown, FollowLatest {
  static const _path = '/display';
  String? _selectedId;
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    listenWhileShown(filteredDisplayEntriesProvider, (_, _) => showNewest());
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
      ref.read(displaySearchProvider.notifier).set(query);

  @override
  Widget build(BuildContext context) {
    final entries = ref.watch(filteredDisplayEntriesProvider);
    final total = ref.watch(displayTotalSeenProvider);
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
              ref.read(displayEntriesProvider.notifier).clear();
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
                              itemExtent: 48,
                              itemBuilder: (context, index) {
                                final entry = entries[index];
                                final isSel = _selectedId == entry.id;
                                final device = devices[entry.deviceId];
                                return _DisplayRow(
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
                            child: _DisplayDetail(
                              key: ValueKey(selected.id),
                              entry: selected,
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
    final mine = ref.watch(deviceDisplayEntriesProvider);
    if (mine.isNotEmpty) {
      return NoMatchState(
        title: S.of(context).displayNoMatchTitle,
        subtitle: S.of(context).displayNoMatchSubtitle,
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
        ref.watch(displayEntriesProvider).isNotEmpty) {
      return const NoDeviceHint();
    }
    return EmptyStateWithPulse(
      icon: LucideIcons.eye,
      title: S.of(context).displayEmptyTitle,
      subtitle:
          S.of(context).displayEmptySubtitle,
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
          Icon(LucideIcons.eye, size: 15, color: ColorTokens.primary),
          const SizedBox(width: 8),
          Text(
            S.of(context).displayTitle,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: isDark ? Colors.white : Colors.black87,
            ),
          ),
          const PageGuideButton(route: '/display'),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: ColorTokens.primary.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              total > count ? '$count / $total' : '$count',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: ColorTokens.primary,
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
                  hintText: S.of(context).displaySearchHint,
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

class _DisplayRow extends StatelessWidget {
  final DisplayEntry entry;
  final bool isSelected;
  final bool isDark;

  /// The sending device's name, shown while every device is listed.
  final String? device;
  final VoidCallback onTap;

  const _DisplayRow({
    super.key,
    required this.entry,
    required this.isSelected,
    required this.isDark,
    required this.device,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final time = DateFormat(
      'HH:mm:ss.SSS',
    ).format(DateTime.fromMillisecondsSinceEpoch(entry.timestamp));
    final image = entry.image;
    final hasImage = image != null && image.isNotEmpty;
    final preview = entry.preview;
    final hasPreview = preview != null && preview.isNotEmpty;
    final muted = TextStyle(fontSize: 10, color: ColorTokens.mutedText(context));

    return FocusableTap(
      onTap: onTap,
      radius: 0,
      child: Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: isSelected
              ? (isDark
                    ? ColorTokens.primary.withValues(alpha: 0.1)
                    : ColorTokens.primary.withValues(alpha: 0.06))
              : null,
          border: Border(
            bottom: BorderSide(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.04)
                  : Colors.black.withValues(alpha: 0.04),
            ),
            left: isSelected
                ? const BorderSide(color: ColorTokens.primary, width: 2)
                : BorderSide.none,
          ),
        ),
        child: Row(
          children: [
            Icon(
              hasImage
                  ? LucideIcons.image
                  : (hasPreview ? LucideIcons.scanLine : LucideIcons.box),
              size: 14,
              color: isSelected ? ColorTokens.primary : ColorTokens.mutedText(context),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.name,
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
                  if (hasPreview)
                    Text(
                      preview,
                      style: muted,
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
                  style: muted,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
            const SizedBox(width: 8),
            Text(
              time,
              style: chromeMono(context, size: 10, color: ColorTokens.mutedText(context)),
            ),
          ],
        ),
      ),
    );
  }
}

class _DisplayDetail extends StatelessWidget {
  final DisplayEntry entry;
  final bool isDark;
  final VoidCallback onClose;
  const _DisplayDetail({
    super.key,
    required this.entry,
    required this.isDark,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    final time = DateFormat(
      'yyyy-MM-dd HH:mm:ss.SSS',
    ).format(DateTime.fromMillisecondsSinceEpoch(entry.timestamp));
    final image = entry.image;
    final preview = entry.preview;
    final heading = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: isDark ? ColorTokens.lightBackground : Colors.black87,
    );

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
                Icon(LucideIcons.eye, size: 14, color: ColorTokens.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    entry.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: ColorTokens.primary,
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
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  icon: Icon(
                    LucideIcons.x,
                    size: 14,
                    color: isDark ? Colors.grey[500] : Colors.grey[600],
                  ),
                  onPressed: onClose,
                  tooltip: S.of(context).close,
                  splashRadius: 14,
                  constraints: const BoxConstraints(
                    minWidth: 28,
                    minHeight: 28,
                  ),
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
                  if (image != null && image.isNotEmpty) ...[
                    Text(S.of(context).displayImage, style: heading),
                    const SizedBox(height: 8),
                    Container(
                      constraints: const BoxConstraints(maxHeight: 320),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF1E1E1E)
                            : const Color(0xFFFAFAFA),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: isDark
                              ? Colors.white.withValues(alpha: 0.06)
                              : Colors.black.withValues(alpha: 0.06),
                        ),
                      ),
                      padding: const EdgeInsets.all(8),
                      alignment: Alignment.center,
                      child: _DisplayImage(base64: image),
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (preview != null && preview.isNotEmpty) ...[
                    Text(S.of(context).displayPreview, style: heading),
                    const SizedBox(height: 4),
                    SelectableText(
                      preview,
                      style: chromeMono(
                        context,
                        size: 12,
                        color: isDark ? Colors.grey.shade400 : ColorTokens.mutedTextLight,
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  Text(S.of(context).value, style: heading),
                  const SizedBox(height: 8),
                  JsonViewer(data: _tree(entry.value)),
                  if (entry.metadata != null) ...[
                    const SizedBox(height: 16),
                    Text(S.of(context).metadata, style: heading),
                    const SizedBox(height: 8),
                    JsonViewer(data: entry.metadata),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Maps and lists show as they are; a lone value under `value`.
  static Object _tree(Object? v) => v is Map || v is List ? v! : {'value': v};
}

/// The picture `display(image:)` sent, from base64 (a `data:` URI too); a
/// note instead when it isn't one.
class _DisplayImage extends StatefulWidget {
  final String base64;

  const _DisplayImage({required this.base64});

  @override
  State<_DisplayImage> createState() => _DisplayImageState();
}

/// Decodes once per picture: the page rebuilds on every new entry.
class _DisplayImageState extends State<_DisplayImage> {
  late Uint8List? _bytes = _decode(widget.base64);

  @override
  void didUpdateWidget(_DisplayImage old) {
    super.didUpdateWidget(old);
    if (old.base64 != widget.base64) _bytes = _decode(widget.base64);
  }

  static Uint8List? _decode(String raw) {
    final comma = raw.indexOf(',');
    try {
      return base64Decode(
        (raw.startsWith('data:') && comma > 0 ? raw.substring(comma + 1) : raw)
            .trim(),
      );
    } on FormatException {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    Widget note(String text) => Text(
      text,
      style: chromeMono(context, size: 11, color: ColorTokens.mutedText(context)),
    );
    if (bytes == null || bytes.isEmpty) {
      return note(S.of(context).displayImageNotBase64(widget.base64.length));
    }
    return Image.memory(
      bytes,
      fit: BoxFit.contain,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) =>
          note(S.of(context).displayImageNotPicture(bytes.length)),
    );
  }
}
