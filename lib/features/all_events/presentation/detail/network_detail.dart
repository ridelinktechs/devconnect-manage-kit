import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../components/layout/segmented_tab_bar.dart';
import '../../../../components/misc/status_badge.dart';
import '../../../../components/text/text_component.dart';
import '../../../../components/viewers/json_viewer.dart';
import '../../../../core/theme/chrome_palette.dart';
import '../../../../core/theme/color_tokens.dart';
import '../../../../core/utils/network/network_url_formatter.dart';
import '../../../../core/theme/theme_provider.dart';
import '../../../../core/utils/format/duration_format.dart';
import '../../../../core/utils/ui/toast_utils.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../../models/network/network_entry.dart';
import '../shared/body_view.dart';
import '../shared/params_tab.dart';
import '../network/headers_view.dart';
import '../network/timing_view.dart';
import '../shared/copy_button.dart';

/// Right-pane detail for network events. Four tabs:
///
/// - **Headers** — request + response headers ([HeadersView]).
/// - **Request** — request body ([BodyView]).
/// - **Response** — response body ([BodyView]).
/// - **Timing** — duration hero + timeline ([TimingView]).
class NetworkDetail extends ConsumerStatefulWidget {
  final NetworkEntry entry;
  final ValueChanged<int>? onTabChanged;
  final ValueChanged<bool>? onJsonModeChanged;

  const NetworkDetail({
    super.key,
    required this.entry,
    this.onTabChanged,
    this.onJsonModeChanged,
  });

  @override
  ConsumerState<NetworkDetail> createState() => _NetworkDetailState();
}

class _NetworkDetailState extends ConsumerState<NetworkDetail>
    with TickerProviderStateMixin {
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = _makeController(
      0,
      (Uri.tryParse(widget.entry.url)?.queryParametersAll.isNotEmpty ?? false)
          ? 5
          : 4,
    );
    _tabController.addListener(_onTabIndexChange);
  }

  TabController _makeController([int initialIndex = 0, int length = 4]) {
    return TabController(
      length: length,
      vsync: this,
      animationDuration: ref.read(tabAnimationProvider),
      initialIndex: initialIndex,
    );
  }

  void _resizeControllerIfNeeded(int newLength) {
    if (_tabController.length == newLength) return;
    final oldIndex = _tabController.index.clamp(0, newLength - 1);
    _tabController.removeListener(_onTabIndexChange);
    _tabController.dispose();
    _tabController = _makeController(oldIndex, newLength);
    _tabController.addListener(_onTabIndexChange);
  }

  void _onTabIndexChange() {
    if (!_tabController.indexIsChanging) {
      widget.onTabChanged?.call(_tabController.index);
    }
  }

  void _rebuildController() {
    final oldIndex = _tabController.index;
    final length = _tabController.length;
    _tabController.removeListener(_onTabIndexChange);
    _tabController.dispose();
    _tabController = _makeController(oldIndex, length);
    _tabController.addListener(_onTabIndexChange);
    setState(() {});
  }

  @override
  void didUpdateWidget(NetworkDetail old) {
    super.didUpdateWidget(old);
    // Resize the TabController only when the URL (and therefore the
    // "Params" tab visibility) actually changes. Doing this in
    // `build()` disposes the controller mid-build which is unsafe.
    if (old.entry.url != widget.entry.url) {
      final hasParams =
          (Uri.tryParse(widget.entry.url)?.queryParametersAll.isNotEmpty) ??
              false;
      _resizeControllerIfNeeded(hasParams ? 5 : 4);
    }
  }

  @override
  void dispose() {
    _tabController.removeListener(_onTabIndexChange);
    _tabController.dispose();
    super.dispose();
  }

  NetworkEntry get entry => widget.entry;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    ref.listen(tabAnimationProvider, (prev, next) {
      if (prev != next) _rebuildController();
    });

    // Postman-style "Params" tab — only shown when the URL actually
    // has a query string. Hidden otherwise to avoid a useless empty
    // tab taking up real estate.
    final hasParams =
        (Uri.tryParse(entry.url)?.queryParametersAll.isNotEmpty) ?? false;
    final loc = S.of(context);
    final tabs = [
      SegmentedTab(
        icon: LucideIcons.tableProperties,
        label: loc.headers,
        count: entry.requestHeaders.length + entry.responseHeaders.length,
      ),
      if (hasParams)
        SegmentedTab(icon: LucideIcons.slidersHorizontal, label: loc.eventsParams),
      SegmentedTab(icon: LucideIcons.upload, label: loc.request),
      SegmentedTab(icon: LucideIcons.download, label: loc.response),
      SegmentedTab(icon: LucideIcons.timer, label: loc.timing),
    ];

    return Column(
      children: [
        // URL bar + actions
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: isDark ? ColorTokens.darkBackground : Colors.white,
            border: Border(
              bottom: BorderSide(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.05)
                    : Colors.black.withValues(alpha: 0.06),
              ),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  HttpMethodBadge(method: entry.method),
                  const SizedBox(width: 8),
                  if (entry.isComplete) ...[
                    StatusBadge(statusCode: entry.statusCode),
                    const SizedBox(width: 8),
                  ] else ...[
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: ColorTokens.warning.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: ColorTokens.warning.withValues(alpha: 0.25),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 10,
                            height: 10,
                            child: CircularProgressIndicator(
                              strokeWidth: 1.5,
                              color: ColorTokens.warning,
                            ),
                          ),
                          const SizedBox(width: 5),
                          TextComponent(
                            S.of(context).inProgressDots,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: ColorTokens.warning,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: Tooltip(
                      message: (() {
                        try {
                          return Uri.decodeFull(entry.url);
                        } catch (_) {
                          return entry.url;
                        }
                      })(),
                      waitDuration: const Duration(milliseconds: 300),
                      child: TextComponent(
                        formatUrlPretty(entry.url),
                        style: chromeMono(
                          context,
                          size: 11,
                          color: isDark
                              ? ColorTokens.lightBackground
                              : Colors.black87,
                          weight: FontWeight.w400,
                        ).copyWith(height: 1.35),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              // Action buttons row
              Row(
                children: [
                  if (entry.duration != null) ...[
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            child: TimingBar(duration: entry.duration!),
                          ),
                          if (NetworkVia.isKnown(entry.via)) ...[
                            const SizedBox(width: 10),
                            _ViaTag(via: entry.via),
                          ],
                        ],
                      ),
                    ),
                  ] else ...[
                    if (NetworkVia.isKnown(entry.via))
                      _ViaTag(via: entry.via),
                    const Spacer(),
                  ],
                  CopyButton(
                    tooltip: S.of(context).copyUrl,
                    icon: LucideIcons.link,
                    onTap: () => _copyText(
                        context, formatUrlOneLine(entry.url), S.of(context).urlCopied),
                  ),
                  const SizedBox(width: 4),
                  CopyButton(
                    tooltip: S.of(context).copyPath,
                    icon: LucideIcons.route,
                    onTap: () {
                      try {
                        final uri = Uri.parse(entry.url);
                        final path = uri.path.isNotEmpty ? uri.path : entry.url;
                        _copyText(context, path, S.of(context).pathCopied);
                      } catch (_) {
                        _copyText(context, entry.url, S.of(context).pathCopied);
                      }
                    },
                  ),
                  const SizedBox(width: 4),
                  CopyButton(
                    tooltip: S.of(context).eventsCopyAsCurl,
                    icon: LucideIcons.terminal,
                    onTap: () => _copyText(
                        context, _buildCurl(entry), S.of(context).curlCopied),
                  ),
                  const SizedBox(width: 4),
                  CopyButton(
                    tooltip: S.of(context).copyRequest,
                    icon: LucideIcons.upload,
                    onTap: () {
                      final body = entry.requestBody;
                      final text = body is String
                          ? body
                          : (body != null
                              ? const JsonEncoder.withIndent('  ')
                                  .convert(body)
                              : '');
                      _copyText(context, text, S.of(context).requestCopied);
                    },
                  ),
                  const SizedBox(width: 4),
                  CopyButton(
                    tooltip: S.of(context).copyResponse,
                    icon: LucideIcons.download,
                    onTap: () {
                      final body = entry.responseBody;
                      final text = body is String
                          ? body
                          : (body != null
                              ? const JsonEncoder.withIndent('  ')
                                  .convert(body)
                              : '');
                      _copyText(context, text, S.of(context).responseCopied);
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
        // Tabs
        SegmentedTabBar(controller: _tabController, tabs: tabs),
        Expanded(
          child: TabBarView(
            controller: _tabController,
            children: [
              LazyTab(
                controller: _tabController,
                index: 0,
                builder: (_) => HeadersView(entry: entry),
              ),
              if (hasParams)
                LazyTab(
                  controller: _tabController,
                  index: 1,
                  builder: (_) => ParamsTab(uri: Uri.parse(entry.url)),
                ),
              LazyTab(
                controller: _tabController,
                index: hasParams ? 2 : 1,
                builder: (_) => BodyView(
                  body: entry.requestBody,
                  label: S.of(context).requestBody,
                  deviceId: entry.deviceId,
                  onJsonModeChanged: widget.onJsonModeChanged,
                ),
              ),
              LazyTab(
                controller: _tabController,
                index: hasParams ? 3 : 2,
                builder: (_) => BodyView(
                  body: entry.responseBody,
                  label: S.of(context).responseBody,
                  deviceId: entry.deviceId,
                  onJsonModeChanged: widget.onJsonModeChanged,
                ),
              ),
              LazyTab(
                controller: _tabController,
                index: hasParams ? 4 : 3,
                builder: (_) => TimingView(entry: entry),
              ),
            ],
          ),
        ),
      ],
    );
  }

  String _buildCurl(NetworkEntry e) {
    final buf = StringBuffer("curl -X ${e.method} '${e.url}'");
    e.requestHeaders.forEach((k, v) {
      buf.write(" \\\n  -H '$k: $v'");
    });
    if (e.requestBody != null) {
      final body = e.requestBody is String
          ? e.requestBody as String
          : const JsonEncoder().convert(e.requestBody);
      buf.write(" \\\n  -d '$body'");
    }
    return buf.toString();
  }
}

/// Tiny 200px-wide linear progress bar + duration label, used in the
/// network detail's URL bar to give an at-a-glance response-time hint.
class TimingBar extends StatelessWidget {
  final int duration;

  const TimingBar({super.key, required this.duration});

  @override
  Widget build(BuildContext context) {
    const maxWidth = 200.0;
    final ratio = (duration / 2000).clamp(0.0, 1.0);

    Color barColor;
    if (duration < 200) {
      barColor = ColorTokens.success;
    } else if (duration < 500) {
      barColor = ColorTokens.warning;
    } else {
      barColor = ColorTokens.error;
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: SizedBox(
          width: maxWidth,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: ratio,
              backgroundColor: barColor.withValues(alpha: 0.08),
              valueColor: AlwaysStoppedAnimation(barColor),
              minHeight: 4,
            ),
          ),
          ),
        ),
        const SizedBox(width: 8),
        TextComponent(
          formatDuration(duration),
          style: chromeMono(
            context,
            size: 11,
            color: barColor,
            weight: FontWeight.w700,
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

/// Compact tag rendered in the action row, right after the [TimingBar].
/// Lower visual weight than the row-1 [HttpMethodBadge] / [StatusBadge]
/// so it doesn't compete for attention with the URL or status.
class _ViaTag extends StatelessWidget {
  final String via;

  const _ViaTag({required this.via});

  @override
  Widget build(BuildContext context) {
    final Color color;
    final String label;
    switch (via) {
      case NetworkVia.fetch:
        color = ColorTokens.info;
        label = 'FETCH';
        break;
      case NetworkVia.xhr:
        color = ColorTokens.warning;
        label = 'XHR';
        break;
      default:
        return const SizedBox.shrink();
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        border: Border.all(
          color: color.withValues(alpha: 0.25),
          width: 1,
        ),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Text(
        label,
        style: chromeMono(
          context,
          size: 9,
          color: color.withValues(alpha: 0.9),
          weight: FontWeight.w700,
        ).copyWith(letterSpacing: 0.3),
      ),
    );
  }
}