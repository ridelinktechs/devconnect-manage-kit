import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/chrome_palette.dart';
import '../../../../core/utils/files/reveal_file.dart';
import '../../../mock_server/presentation/shared/rule_templates.dart';
import '../../../round/provider/round_providers.dart';
import '../../provider/network_control.dart';
import '../../../../components/labels/device_source.dart';
import '../../../../components/layout/segmented_tab_bar.dart';
import '../../../../components/misc/status_badge.dart';
import '../../../../components/text/text_component.dart';
import '../../../../components/viewers/json_viewer.dart';
import '../../../../core/theme/color_tokens.dart';
import '../../../../core/theme/theme_provider.dart';
import '../../../../core/utils/code/code_generator.dart';
import '../../../../core/utils/network/network_url_formatter.dart';
import '../../../../core/utils/files/screenshot_filename.dart';
import '../../../../core/utils/ui/toast_utils.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../../models/network/network_entry.dart';
import '../../../../server/providers/server_providers.dart';
import '../detail/body_tab.dart';
import '../detail/entry_notes.dart';
import '../detail/headers_tab.dart';
import '../detail/timing_tab.dart';
import '../shared/copy_action_chip.dart';
import '../shared/detect_blob_payload.dart';
import '../shared/header_icon_button.dart';
import '../shared/params_tab.dart';
import 'edit_resend_dialog.dart';
import 'request_screenshot.dart';

/// Right-pane detail panel that swaps content based on the selected
/// network request. Owns the screenshot machinery (full + per-tab) and
/// the capture flash/saved-toast overlays. Routes per-tab content to
/// [HeadersTab] / [BodyTab] / [TimingTab].
class RequestDetailPanel extends ConsumerStatefulWidget {
  final NetworkEntry entry;
  final VoidCallback onClose;

  const RequestDetailPanel({
    super.key,
    required this.entry,
    required this.onClose,
  });

  @override
  ConsumerState<RequestDetailPanel> createState() =>
      _RequestDetailPanelState();
}

class _RequestDetailPanelState extends ConsumerState<RequestDetailPanel>
    with TickerProviderStateMixin {
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: _hasParams(widget.entry.url) ? 5 : 4,
      vsync: this,
      animationDuration: ref.read(tabAnimationProvider),
    );
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  void _rebuildController() {
    final oldIndex = _tabController.index;
    _tabController.dispose();
    _tabController = TabController(
      length: _tabController.length,
      vsync: this,
      animationDuration: ref.read(tabAnimationProvider),
      initialIndex: oldIndex,
    );
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final entry = widget.entry;
    final device = ref.watch(namesSourceProvider)
        ? ref
              .watch(connectedDevicesProvider)
              .where((d) => d.deviceId == entry.deviceId)
              .firstOrNull
        : null;

    // Decide whether to surface the "Params" tab. The tab only exists
    // when the URL has at least one `?key=value` segment — Postman-style
    // gating so the tab list never shows a useless empty tab.
    final hasParams = _hasParams(entry.url);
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

    // Keep the controller in sync with the tab list length. Without
    // this, switching from a param-less request to a param-heavy one
    // (or vice versa) crashes the TabBarView.
    if (_tabController.length != tabs.length) {
      final oldIndex = _tabController.index.clamp(0, tabs.length - 1);
      _tabController.dispose();
      _tabController = TabController(
        length: tabs.length,
        vsync: this,
        animationDuration: ref.read(tabAnimationProvider),
        initialIndex: oldIndex,
      );
    }

    ref.listen(tabAnimationProvider, (prev, next) {
      if (prev != next) _rebuildController();
    });

    return Column(
      children: [
        // ---- Header bar ----
        Container(
          color: isDark ? ColorTokens.darkBackground : Colors.white,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Row 1: method + status (left) and action buttons (right).
              // Kept on its own line so the URL row below can take the
              // full width without competing for horizontal space.
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 4, 6),
                child: Row(
                  children: [
                    HttpMethodBadge(method: entry.method),
                    const SizedBox(width: 6),
                    if (entry.isComplete)
                      StatusBadge(statusCode: entry.statusCode)
                    else
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: ColorTokens.warning.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(4),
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
                    const SizedBox(width: 10),
                    Expanded(
                      child: device == null
                          ? const SizedBox.shrink()
                          : Align(
                              alignment: Alignment.centerLeft,
                              child: DeviceSource(
                                platform: device.platform,
                                source: '${device.appName} · ${device.deviceName}',
                              ),
                            ),
                    ),
                    HeaderIconButton(
                      icon: LucideIcons.repeat,
                      tooltip: entry.bodyReplayable
                          ? S.of(context).networkReplay
                          : S.of(context).networkReplayUnavailable,
                      onPressed: entry.bodyReplayable
                          ? () => replayNetworkRequest(context, ref, entry)
                          : null,
                    ),
                    const SizedBox(width: 2),
                    HeaderIconButton(
                      icon: LucideIcons.squarePen,
                      tooltip: S.of(context).networkEditResend,
                      onPressed: _editAndResend,
                    ),
                    const SizedBox(width: 2),
                    HeaderIconButton(
                      icon: LucideIcons.serverCog,
                      tooltip: entry.isComplete && entry.statusCode > 0
                          ? S.of(context).networkCreateMock
                          : S.of(context).networkCreateMockUnavailable,
                      onPressed: entry.isComplete && entry.statusCode > 0
                          ? _createMock
                          : null,
                    ),
                    const SizedBox(width: 2),
                    // Screenshot buttons
                    Tooltip(
                      message: S.of(context).captureFullTooltip,
                      waitDuration: const Duration(milliseconds: 400),
                      child: HeaderIconButton(
                        icon: LucideIcons.camera,
                        tooltip: S.of(context).captureFull,
                        onPressed: _takeFullScreenshot,
                      ),
                    ),
                    const SizedBox(width: 2),
                    Tooltip(
                      message: S.of(context).captureTabTooltip,
                      waitDuration: const Duration(milliseconds: 400),
                      child: HeaderIconButton(
                        icon: LucideIcons.scanLine,
                        tooltip: S.of(context).captureTab,
                        onPressed: _takeTabScreenshot,
                      ),
                    ),
                    const SizedBox(width: 2),
                    // Close button
                    HeaderIconButton(
                      icon: LucideIcons.x,
                      tooltip: S.of(context).close,
                      onPressed: widget.onClose,
                    ),
                  ],
                ),
              ),

              // Row 2: full URL on its own line, multi-line so a long
              // URL stays readable. Selectable so the user can drag
              // a substring (e.g. an ID) into the clipboard.
              Padding(
                padding:
                    const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: SelectableText(
                  _decoded(entry.url),
                  style: chromeMono(
                    context,
                    size: 12,
                    color: isDark ? Colors.white : Colors.black87,
                    weight: FontWeight.w400,
                  ).copyWith(height: 1.4),
                  maxLines: 2,
                ),
              ),

              // Row 3: timing + via tag on a single meta line. Subtle
              // border-bottom separates the header from the tab bar.
              Container(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: isDark
                          ? Colors.white.withValues(alpha: 0.06)
                          : Colors.black.withValues(alpha: 0.06),
                      width: 1,
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    if (entry.duration != null) ...[
                      Flexible(child: TimingBar(duration: entry.duration!)),
                    ],
                    if (NetworkVia.isKnown(entry.via)) ...[
                      const SizedBox(width: 8),
                      Builder(builder: (context) {
                        final viaColor = entry.via == NetworkVia.fetch
                            ? ColorTokens.info
                            : ColorTokens.warning;
                        return Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: viaColor.withValues(alpha: 0.10),
                            border: Border.all(
                              color: viaColor.withValues(alpha: 0.22),
                              width: 1,
                            ),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            entry.via.toUpperCase(),
                            style: chromeMono(
                              context,
                              size: 9,
                              color: viaColor,
                              weight: FontWeight.w700,
                            ).copyWith(letterSpacing: 0.3),
                          ),
                        );
                      }),
                    ],
                    if (entry.bodyTruncated || entry.replayOf != null) ...[
                      const SizedBox(width: 8),
                      Flexible(child: EntryNotes(entry: entry)),
                    ],
                  ],
                ),
              ),

              const SizedBox(height: 6),

              // Copy actions row
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    CopyActionChip(
                      icon: LucideIcons.link,
                      label: S.of(context).copyUrl,
                      onTap: () {
                        // Decoded single-line URL: %2C → ',' so the
                        // pasted value is readable, but still a valid URL.
                        Clipboard.setData(
                            ClipboardData(text: formatUrlOneLine(entry.url)));
                        _showCopied(S.of(context).urlCopied);
                      },
                    ),
                    CopyActionChip(
                      icon: LucideIcons.route,
                      label: S.of(context).copyPath,
                      onTap: () {
                        try {
                          final uri = Uri.parse(entry.url);
                          final path = uri.path.isNotEmpty ? uri.path : entry.url;
                          Clipboard.setData(ClipboardData(text: path));
                          _showCopied(S.of(context).pathCopied);
                        } catch (_) {
                          Clipboard.setData(ClipboardData(text: entry.url));
                          _showCopied(S.of(context).pathCopied);
                        }
                      },
                    ),
                    CopyActionChip(
                      icon: LucideIcons.terminal,
                      label: S.of(context).copyCurl,
                      onTap: () {
                        Clipboard.setData(
                            ClipboardData(text: _buildCurl(entry)));
                        _showCopied(S.of(context).curlCopied);
                      },
                    ),
                    CopyActionChip(
                      icon: LucideIcons.upload,
                      label: S.of(context).copyRequest,
                      onTap: () {
                        final body = entry.requestBody;
                        final text = body is String
                            ? body
                            : (body != null
                                ? const JsonEncoder.withIndent('  ')
                                    .convert(body)
                                : '');
                        Clipboard.setData(ClipboardData(text: text));
                        _showCopied(S.of(context).requestCopied);
                      },
                    ),
                    CopyActionChip(
                      icon: LucideIcons.download,
                      label: S.of(context).copyResponse,
                      onTap: () {
                        final body = entry.responseBody;
                        final text = body is String
                            ? body
                            : (body != null
                                ? const JsonEncoder.withIndent('  ')
                                    .convert(body)
                                : '');
                        Clipboard.setData(ClipboardData(text: text));
                        _showCopied(S.of(context).responseCopied);
                      },
                    ),
                  ],
                ),
              ),

              // Tabs
              SegmentedTabBar(controller: _tabController, tabs: tabs),
            ],
          ),
        ),

        // ---- Tab views ----
        Expanded(
          child: Container(
            color: isDark ? ColorTokens.darkSurface : ColorTokens.lightSurface,
            child: TabBarView(
              controller: _tabController,
              children: [
                LazyTab(
                  controller: _tabController,
                  index: 0,
                  builder: (_) => HeadersTab(entry: entry),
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
                  builder: (_) => BodyTab(
                    body: entry.requestBody,
                    label: S.of(context).request,
                    deviceId: entry.deviceId,
                  ),
                ),
                LazyTab(
                  controller: _tabController,
                  index: hasParams ? 3 : 2,
                  builder: (_) => BodyTab(
                    body: entry.responseBody,
                    label: S.of(context).response,
                    deviceId: entry.deviceId,
                    openUrl: entry.method == 'GET' &&
                            entry.url.startsWith(RegExp('https?://'))
                        ? entry.url
                        : null,
                  ),
                ),
                LazyTab(
                  controller: _tabController,
                  index: hasParams ? 4 : 3,
                  builder: (_) => TimingTab(entry: entry),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// Adds a switched-off rule answering like this response and opens it on
  /// the Mock Server page, unless an edit is open there.
  void _createMock() {
    final entry = widget.entry;
    final rule = mockRuleFromResponse(entry);
    ref.read(mockRulesProvider.notifier).add(rule);
    final editing = ref.read(mockEditorDirtyProvider).value;
    if (!editing) ref.read(selectedMockRuleIdProvider.notifier).set(rule.id);
    showSuccessToast(
      context,
      message: S.of(context).networkMockAdded(rule.name),
      subtitle: [
        if (detectBlobPayload(entry.responseBody).$1 != null)
          S.of(context).networkMockBinaryBodyEmpty,
        if (entry.bodyTruncated) S.of(context).networkMockBodyCut,
        editing
            ? S.of(context).networkMockSaveEditingFirst
            : S.of(context).networkMockCheckThenEnable,
      ].join(' '),
    );
    if (!editing) context.go('/mock-server');
  }

  Future<void> _editAndResend() async {
    final edit = await showEditResendDialog(context, widget.entry);
    if (edit == null || !mounted) return;
    await replayNetworkRequest(context, ref, widget.entry, edit: edit);
  }

  /// Whether [url] has query params the Params tab can list; one that
  /// isn't UTF-8 (`?q=caf%E9`) can't be decoded, so the tab is left out.
  bool _hasParams(String url) {
    try {
      return Uri.tryParse(url)?.queryParametersAll.isNotEmpty ?? false;
    } on FormatException {
      return false;
    }
  }

  // ---- Screenshot ----

  Future<void> _captureAndSave(Widget screenshotWidget, {String? fileName}) async {
    try {
      _showCaptureFlash();

      final overlayKey = GlobalKey();
      final theme = Theme.of(context);

      late OverlayEntry overlayEntry;
      overlayEntry = OverlayEntry(
        builder: (_) => Positioned(
          left: -10000,
          top: 0,
          child: RepaintBoundary(
            key: overlayKey,
            child: Theme(
              data: theme,
              child: Material(
                child: SizedBox(
                  width: 600,
                  child: screenshotWidget,
                ),
              ),
            ),
          ),
        ),
      );

      Overlay.of(context).insert(overlayEntry);
      await Future.delayed(const Duration(milliseconds: 300));

      final boundary = overlayKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary == null) {
        overlayEntry.remove();
        return;
      }

      final image = await boundary.toImage(pixelRatio: 2.0);
      final byteData =
          await image.toByteData(format: ui.ImageByteFormat.png);
      overlayEntry.remove();

      if (byteData == null) return;

      final pngBytes = byteData.buffer.asUint8List();
      final baseName = (fileName == null || fileName.isEmpty)
          ? 'devconnect_network_${DateTime.now().millisecondsSinceEpoch}'
          : fileName;
      final outName =
          baseName.endsWith('.png') ? baseName : '$baseName.png';
      final location = await getSaveLocation(
        suggestedName: outName,
        acceptedTypeGroups: [
          const XTypeGroup(label: 'PNG Image', extensions: ['png']),
        ],
      );

      if (location == null) return;

      final file = File(location.path);
      await file.writeAsBytes(pngBytes);

      if (mounted) _showSavedToast(file.path);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: TextComponent('${S.of(context).screenshotFailed}: $e'),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    }
  }

  void _showCaptureFlash() {
    final overlay = Overlay.of(context);
    late OverlayEntry flashEntry;
    flashEntry = OverlayEntry(
      builder: (_) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0.35, end: 0.0),
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOut,
        onEnd: () {
          if (flashEntry.mounted) flashEntry.remove();
        },
        builder: (context, value, _) => IgnorePointer(
          child: Container(
            color: Colors.white.withValues(alpha: value),
          ),
        ),
      ),
    );
    overlay.insert(flashEntry);
  }

  void _showSavedToast(String path) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final overlay = Overlay.of(context);
    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => Positioned(
        bottom: 32,
        left: 0,
        right: 0,
        child: Center(
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 400),
            curve: Curves.easeOutCubic,
            builder: (context, value, child) => Opacity(
              opacity: value,
              child: Transform.translate(
                offset: Offset(0, 20 * (1 - value)),
                child: Transform.scale(
                  scale: 0.92 + 0.08 * value,
                  child: child,
                ),
              ),
            ),
            child: Material(
              color: Colors.transparent,
              child: Container(
                constraints: const BoxConstraints(maxWidth: 380),
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF131A24)
                      : const Color(0xFFFFFFFF),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.06)
                        : Colors.black.withValues(alpha: 0.06),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.3),
                      blurRadius: 32,
                      offset: const Offset(0, 8),
                    ),
                    if (isDark)
                      BoxShadow(
                        color: ColorTokens.success.withValues(alpha: 0.08),
                        blurRadius: 40,
                        spreadRadius: -4,
                      ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      height: 3,
                      margin: const EdgeInsets.symmetric(horizontal: 40),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            ColorTokens.success.withValues(alpha: 0.0),
                            ColorTokens.success,
                            ColorTokens.success.withValues(alpha: 0.0),
                          ],
                        ),
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(16),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
                      child: Row(
                        children: [
                          Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [
                                  ColorTokens.success.withValues(alpha: 0.2),
                                  ColorTokens.success.withValues(alpha: 0.08),
                                ],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              ),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: ColorTokens.success
                                    .withValues(alpha: 0.2),
                              ),
                            ),
                            child: const Icon(
                              LucideIcons.checkCheck,
                              size: 18,
                              color: ColorTokens.success,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                TextComponent(
                                  S.of(context).screenshotSaved,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: isDark
                                        ? ColorTokens.lightBackground
                                        : const Color(0xFF1E293B),
                                    letterSpacing: -0.2,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                TextComponent(
                                  path.split('/').last,
                                  style: chromeMono(
                                    context,
                                    size: 11,
                                    color: isDark
                                        ? Colors.grey.shade500
                                        : Colors.grey.shade600,
                                    weight: FontWeight.w400,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          GestureDetector(
                            onTap: () {
                              entry.remove();
                              revealFile(path);
                            },
                            child: MouseRegion(
                              cursor: SystemMouseCursors.click,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 7),
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: isDark
                                        ? [
                                            const Color(0xFF1A2332),
                                            const Color(0xFF1E2A3A),
                                          ]
                                        : [
                                            const Color(0xFFF0F4F8),
                                            const Color(0xFFE8EDF2),
                                          ],
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                  ),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: isDark
                                        ? Colors.white.withValues(alpha: 0.1)
                                        : Colors.black.withValues(alpha: 0.08),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      LucideIcons.folderOpen,
                                      size: 13,
                                      color: isDark
                                          ? ColorTokens.lightBackground
                                          : const Color(0xFF374151),
                                    ),
                                    const SizedBox(width: 6),
                                    TextComponent(
                                      S.of(context).reveal,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w500,
                                        color: isDark
                                            ? ColorTokens.lightBackground
                                            : const Color(0xFF374151),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Tooltip(message: S.of(context).close, child: GestureDetector(
                            onTap: () => entry.remove(),
                            child: MouseRegion(
                              cursor: SystemMouseCursors.click,
                              child: Container(
                                width: 28,
                                height: 28,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(6),
                                  color: isDark
                                      ? Colors.white.withValues(alpha: 0.04)
                                      : Colors.black.withValues(alpha: 0.04),
                                ),
                                child: Icon(LucideIcons.x,
                                    size: 13,
                                    color: isDark
                                        ? Colors.grey[600]
                                        : ColorTokens.mutedTextLight),
                              ),
                            ),
                          )),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    overlay.insert(entry);
    Future.delayed(const Duration(seconds: 5), () {
      if (entry.mounted) entry.remove();
    });
  }

  Future<void> _takeFullScreenshot() async {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final subject = _urlPath(widget.entry.url);
    final fileName = buildRichScreenshotName(
      type: 'network',
      subject: subject,
      suffix: '_full',
    );
    await _captureAndSave(_screenshot(isDark), fileName: fileName);
  }

  Future<void> _takeTabScreenshot() async {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final subject = _urlPath(widget.entry.url);
    final fileName = buildRichScreenshotName(
      type: 'network',
      subject: subject,
      suffix: '_tab',
    );
    // Screenshots know 4 tabs; a Params tab shifts the rest and shoots the whole request.
    final index = _tabController.index;
    final tab = _tabController.length == 4
        ? index
        : index == 1
            ? null
            : index > 1
                ? index - 1
                : index;
    await _captureAndSave(_screenshot(isDark, tabIndex: tab),
        fileName: fileName);
  }

  String _urlPath(String url) {
    try {
      final p = Uri.parse(url).path;
      return p.isEmpty ? url : p;
    } catch (_) {
      return url;
    }
  }

  /// Decode percent-encoded characters so users see `,` instead of
  /// `%2C` etc. — matches the All Events detail panel.
  String _decoded(String url) {
    try {
      return Uri.decodeFull(url);
    } catch (_) {
      return url;
    }
  }

  /// This request as a screenshot, or only its tab [tabIndex].
  RequestScreenshot _screenshot(bool isDark, {int? tabIndex}) {
    final devices = ref.read(connectedDevicesProvider);
    final platform = devices
            .where((d) => d.deviceId == widget.entry.deviceId)
            .map((d) => d.platform)
            .firstOrNull ??
        'react_native';
    return RequestScreenshot(
      entry: widget.entry,
      isDark: isDark,
      tabIndex: tabIndex,
      viewMode: ref.read(bodyViewModeProvider),
      codeLang: CodeGenerator.langForPlatform(platform),
    );
  }

  void _showCopied(String message) {
    showCopiedToast(context, label: message);
  }

  String _buildCurl(NetworkEntry entry) {
    final buf = StringBuffer("curl -X ${entry.method} '${entry.url}'");
    entry.requestHeaders.forEach((k, v) {
      buf.write(" \\\n  -H '$k: $v'");
    });
    if (entry.requestBody != null) {
      final body = entry.requestBody is String
          ? entry.requestBody as String
          : const JsonEncoder().convert(entry.requestBody);
      buf.write(" \\\n  -d '$body'");
    }
    return buf.toString();
  }
}