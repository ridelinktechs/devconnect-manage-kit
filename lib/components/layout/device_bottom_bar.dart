import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/theme/chrome_palette.dart';
import '../../core/theme/color_tokens.dart';
import '../../core/utils/app/reload_apps.dart';
import '../../core/utils/app/sdk_version.dart';
import '../../core/utils/scroll/smooth_scroll_controller.dart';
import '../../features/last_connected/presentation/session/session_files.dart';
import '../../features/last_connected/provider/last_connected_providers.dart';
import '../../l10n/generated/app_localizations.dart';
import 'deep_link_dialog.dart';
import '../../models/device_info.dart';
import '../../server/providers/server_providers.dart';

/// Bottom bar listing connected devices; picking one scopes the app to it.
/// The selected chip is a raised segment — the platform glyph keeps the
/// only color, so a row of devices stays calm.
class DeviceBottomBar extends ConsumerStatefulWidget {
  const DeviceBottomBar({super.key});

  @override
  ConsumerState<DeviceBottomBar> createState() => _DeviceBottomBarState();
}

class _DeviceBottomBarState extends ConsumerState<DeviceBottomBar> {
  final _scrollController = SmoothScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ref = this.ref;
    final devices = ref.watch(connectedDevicesProvider);
    final selectedId = ref.watch(selectedDeviceProvider);
    final hidden = ref.watch(hiddenDevicesProvider);
    final palette = ChromePalette.of(context);
    final loc = S.of(context);
    final isDark = palette.isDark;

    if (devices.isEmpty) return const SizedBox.shrink();
    final selected = devices.where((d) => d.deviceId == selectedId).toList();
    final targets = selected.isNotEmpty ? selected : devices;

    return Container(
      height: 44,
      decoration: BoxDecoration(
        color: isDark ? ColorTokens.darkSurface : Colors.white,
        border: Border(top: BorderSide(color: palette.border)),
      ),
      child: Row(
        children: [
          const SizedBox(width: 14),
          _LiveCount(
            label: loc.devicesConnected(devices.length),
            palette: palette,
          ),
          const SizedBox(width: 12),
          Container(width: 1, height: 16, color: palette.border),
          const SizedBox(width: 8),
          // "All" chip when multiple devices
          if (devices.length > 1) ...[
            _DeviceChip(
              label: loc.devicesAll,
              subtitle: loc.devicesCount(
                devices.where((d) => !hidden.contains(d.deviceId)).length,
              ),
              icon: LucideIcons.layers,
              color: ColorTokens.primary,
              isSelected: selectedId == allDevicesValue,
              palette: palette,
              onTap: () => ref
                  .read(selectedDeviceProvider.notifier)
                  .select(allDevicesValue),
            ),
            const SizedBox(width: 4),
          ],
          // Device chips
          Expanded(
            child: ListView.separated(
              controller: _scrollController,
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 2),
              itemCount: devices.length,
              separatorBuilder: (_, _) => const SizedBox(width: 4),
              itemBuilder: (context, index) {
                final d = devices[index];
                final isActive = selectedId == d.deviceId;
                final isHidden = hidden.contains(d.deviceId);
                final (icon, color) = platformLook(d.platform, isDark: isDark);
                return _DeviceChip(
                  label: d.appName,
                  // What tells two simulators running the app apart.
                  subtitle: {
                    _platformLabel(d.platform),
                    d.deviceName,
                    d.osVersion,
                  }.where((s) => s.isNotEmpty).join(' · '),
                  icon: icon,
                  color: color,
                  isSelected: isActive,
                  palette: palette,
                  device: d,
                  sdkVersion: reportedSdkVersion(
                    d.sdkVersion,
                    platform: d.platform,
                  ),
                  hidden: isHidden,
                  onToggleHidden: devices.length > 1 || isHidden
                      ? () {
                          if (!isHidden && isActive) {
                            ref
                                .read(selectedDeviceProvider.notifier)
                                .select(allDevicesValue);
                          }
                          ref
                              .read(hiddenDevicesProvider.notifier)
                              .toggle(d.deviceId);
                        }
                      : null,
                  onTap: () => ref
                      .read(selectedDeviceProvider.notifier)
                      .select(d.deviceId),
                );
              },
            ),
          ),
          // Device tools for the selected app, or every app when none is.
          Container(width: 1, height: 16, color: palette.border),
          const SizedBox(width: 6),
          if (selected.length == 1)
            _BarButton(
              icon: LucideIcons.fileDown,
              tooltip: loc.historyExportSession,
              palette: palette,
              onPressed: () => exportSession(
                context,
                ref,
                ref.read(lastConnectedProvider.notifier).snapshot(selected.single),
              ),
            ),
          _BarButton(
            icon: LucideIcons.link,
            tooltip: loc.deepLinkTitle,
            palette: palette,
            onPressed: () => openDeepLink(context, ref, targets),
          ),
          if (targets.any((d) => _isReactNative(d.platform)))
            _BarButton(
              icon: LucideIcons.squareMenu,
              tooltip: loc.devMenu,
              palette: palette,
              onPressed: () {
                final handler = ref.read(wsMessageHandlerProvider);
                for (final d in targets) {
                  if (_isReactNative(d.platform)) {
                    handler.showDevMenu(d.deviceId);
                  }
                }
              },
            ),
          for (final a in reloadActionsFor(targets, loc))
            _BarButton(
              icon: a.icon,
              tooltip:
                  '${a.label} (${reloadShortcutLabel(hotRestart: a.hotRestart)})',
              palette: palette,
              onPressed: () =>
                  reloadApps(context, ref, hotRestart: a.hotRestart),
            ),
          const SizedBox(width: 10),
        ],
      ),
    );
  }
}

bool _isReactNative(String platform) => const {
  'react_native',
  'reactnative',
  'rn',
}.contains(platform.toLowerCase());

class _BarButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final ChromePalette palette;
  final VoidCallback onPressed;

  const _BarButton({
    required this.icon,
    required this.tooltip,
    required this.palette,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onPressed,
      tooltip: tooltip,
      icon: Icon(icon, size: 14),
      style: IconButton.styleFrom(
        foregroundColor: palette.textMuted,
        fixedSize: const Size.square(28),
        minimumSize: const Size.square(28),
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      ),
    );
  }
}

// ---- Live count ----

/// "● 2 connected" — a static dot with a soft halo; the bar is on screen
/// all day, so nothing here pulses.
class _LiveCount extends StatelessWidget {
  final String label;
  final ChromePalette palette;

  const _LiveCount({required this.label, required this.palette});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(
            color: palette.success,
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: palette.success.withValues(alpha: 0.25),
                spreadRadius: 2.5,
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w500,
            color: palette.textMuted,
          ),
        ),
      ],
    );
  }
}

// ---- Device Chip ----

class _DeviceChip extends StatefulWidget {
  final String label;
  final String subtitle;
  final IconData icon;
  final Color color;
  final bool isSelected;
  final ChromePalette palette;
  final DeviceInfo? device;

  /// Shown in the details popup; null when unknown.
  final String? sdkVersion;
  final VoidCallback onTap;

  /// Whether the device is hidden from "All devices": its chip stays, faded.
  final bool hidden;

  /// Hides the device from "All devices" or shows it there again; null
  /// where hiding means nothing, as on the "All" chip.
  final VoidCallback? onToggleHidden;

  const _DeviceChip({
    required this.label,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.isSelected,
    required this.palette,
    this.device,
    this.sdkVersion,
    required this.onTap,
    this.hidden = false,
    this.onToggleHidden,
  });

  @override
  State<_DeviceChip> createState() => _DeviceChipState();
}

class _DeviceChipState extends State<_DeviceChip> {
  bool _hovered = false;
  OverlayEntry? _overlayEntry;

  @override
  void dispose() {
    _removeOverlay();
    super.dispose();
  }

  void _showPopup() {
    if (widget.device == null) return;
    _removeOverlay();

    final renderBox = context.findRenderObject() as RenderBox;
    final offset = renderBox.localToGlobal(Offset.zero);
    final size = renderBox.size;

    _overlayEntry = OverlayEntry(
      builder: (context) => _DevicePopup(
        device: widget.device!,
        sdkVersion: widget.sdkVersion,
        icon: widget.icon,
        color: widget.color,
        isDark: widget.palette.isDark,
        anchor: Offset(offset.dx + size.width / 2, offset.dy),
        onDismiss: _removeOverlay,
      ),
    );
    Overlay.of(context).insert(_overlayEntry!);
  }

  void _removeOverlay() {
    _overlayEntry?.remove();
    _overlayEntry = null;
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final selected = widget.isSelected;
    // Transparent variants of the same colors, so hover/selection fade
    // instead of flashing through black.
    final background = selected
        ? p.selected
        : _hovered
        ? p.hover
        : p.hover.withValues(alpha: 0);
    return Center(
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) {
          setState(() => _hovered = false);
          _removeOverlay();
        },
        child: GestureDetector(
          onTap: widget.onTap,
          onLongPress: _showPopup,
          onSecondaryTap: _showPopup,
          child: Semantics(
            button: true,
            selected: selected,
            child: AnimatedContainer(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 140),
              height: 30,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: background,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: selected ? p.border : p.border.withValues(alpha: 0),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedOpacity(
                    opacity: widget.hidden ? 0.45 : 1,
                    duration: const Duration(milliseconds: 140),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(widget.icon, size: 13, color: widget.color),
                        const SizedBox(width: 7),
                        Text(
                          widget.label,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: selected
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: selected || _hovered ? p.text : p.textMuted,
                          ),
                        ),
                        const SizedBox(width: 6),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 260),
                          child: Text(
                            widget.subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10.5,
                              color: p.textMuted,
                            ),
                          ),
                        ),
                        if (widget.device?.trust case final trust?) ...[
                          const SizedBox(width: 6),
                          _TrustBadge(trust: trust, palette: p),
                        ],
                      ],
                    ),
                  ),
                  if (widget.onToggleHidden case final toggle?) ...[
                    const SizedBox(width: 4),
                    Visibility(
                      visible: _hovered || widget.hidden,
                      maintainSize: true,
                      maintainAnimation: true,
                      maintainState: true,
                      child: _HideButton(
                        hidden: widget.hidden,
                        palette: p,
                        onTap: toggle,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The chip's eye: hides its device from "All devices", or, crossed out
/// while it's hidden, shows it there again.
class _HideButton extends StatelessWidget {
  final bool hidden;
  final ChromePalette palette;
  final VoidCallback onTap;

  const _HideButton({
    required this.hidden,
    required this.palette,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final loc = S.of(context);
    return Tooltip(
      message: hidden ? loc.deviceShow : loc.deviceHide,
      child: Semantics(
        button: true,
        child: GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: SizedBox.square(
            dimension: 18,
            child: Icon(
              hidden ? LucideIcons.eyeOff : LucideIcons.eye,
              size: 12,
              color: hidden ? palette.text : palette.textMuted,
            ),
          ),
        ),
      ),
    );
  }
}

/// How the app reached this desktop: on this machine, paired, or over
/// Wi-Fi without pairing (commands refused, credentials masked).
class _TrustBadge extends StatelessWidget {
  final String trust;
  final ChromePalette palette;

  const _TrustBadge({required this.trust, required this.palette});

  @override
  Widget build(BuildContext context) {
    final (label, dot) = switch (trust) {
      'loopback' => (S.of(context).shellTrustLocal, palette.textMuted),
      'pairing' => (S.of(context).shellTrustPaired, palette.success),
      _ => (S.of(context).shellTrustNotPaired, ColorTokens.warning),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        border: Border.all(color: palette.border),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 5,
            height: 5,
            decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
          ),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w500,
              color: palette.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}

// ---- Hover Popup ----

class _DevicePopup extends StatefulWidget {
  final DeviceInfo device;
  final String? sdkVersion;
  final IconData icon;
  final Color color;
  final bool isDark;
  final Offset anchor;
  final VoidCallback onDismiss;

  const _DevicePopup({
    required this.device,
    required this.sdkVersion,
    required this.icon,
    required this.color,
    required this.isDark,
    required this.anchor,
    required this.onDismiss,
  });

  @override
  State<_DevicePopup> createState() => _DevicePopupState();
}

class _DevicePopupState extends State<_DevicePopup>
    with SingleTickerProviderStateMixin {
  late AnimationController _animController;
  late Animation<double> _fadeAnim;
  late Animation<Offset> _slideAnim;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
    );
    _fadeAnim = CurvedAnimation(parent: _animController, curve: Curves.easeOut);
    _slideAnim = Tween<Offset>(
      begin: const Offset(0, 8),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _animController, curve: Curves.easeOut));
    _animController.forward();
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.device;
    final color = widget.color;
    final isDark = widget.isDark;

    const popupWidth = 240.0;

    // Position popup above the chip, centered
    final left = (widget.anchor.dx - popupWidth / 2).clamp(
      8.0,
      MediaQuery.of(context).size.width - popupWidth - 8,
    );
    final top = widget.anchor.dy - 8; // 8px gap above chip

    return Stack(
      children: [
        // Dismiss on tap outside — uses opaque to not block chip clicks
        Positioned.fill(
          child: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (_) => widget.onDismiss(),
          ),
        ),
        Positioned(
          left: left,
          bottom: MediaQuery.of(context).size.height - top,
          child: FadeTransition(
            opacity: _fadeAnim,
            child: AnimatedBuilder(
              animation: _slideAnim,
              builder: (context, child) {
                return Transform.translate(
                  offset: _slideAnim.value,
                  child: child,
                );
              },
              child: MouseRegion(
                // Keep popup visible while hovering it
                onEnter: (_) {},
                onExit: (_) => widget.onDismiss(),
                child: Material(
                  type: MaterialType.transparency,
                  child: Container(
                    width: popupWidth,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: isDark ? ColorTokens.darkBackground : Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: color.withValues(alpha: 0.25)),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(
                            alpha: isDark ? 0.4 : 0.12,
                          ),
                          blurRadius: 20,
                          offset: const Offset(0, -4),
                        ),
                        BoxShadow(
                          color: color.withValues(alpha: 0.08),
                          blurRadius: 16,
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Header
                        Row(
                          children: [
                            Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: color.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(9),
                                border: Border.all(
                                  color: color.withValues(alpha: 0.2),
                                ),
                              ),
                              child: Icon(widget.icon, size: 16, color: color),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    d.appName,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: isDark
                                          ? Colors.white
                                          : Colors.black87,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  Text(
                                    _platformLabel(d.platform),
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                      color: color,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            // Connected indicator
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: ColorTokens.success.withValues(
                                  alpha: 0.12,
                                ),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 5,
                                    height: 5,
                                    decoration: BoxDecoration(
                                      color: ColorTokens.success,
                                      shape: BoxShape.circle,
                                      boxShadow: [
                                        BoxShadow(
                                          color: ColorTokens.success.withValues(
                                            alpha: 0.5,
                                          ),
                                          blurRadius: 4,
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    S.of(context).shellDeviceLive,
                                    style: TextStyle(
                                      fontSize: 9,
                                      fontWeight: FontWeight.w600,
                                      color: ColorTokens.success,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        // Divider
                        Container(
                          height: 1,
                          color: isDark
                              ? Colors.white.withValues(alpha: 0.06)
                              : Colors.black.withValues(alpha: 0.05),
                        ),
                        const SizedBox(height: 10),
                        // Info rows
                        _PopupInfoRow(
                          icon: LucideIcons.monitor,
                          label: S.of(context).eventsDevice,
                          value: d.deviceName,
                          isDark: isDark,
                        ),
                        const SizedBox(height: 6),
                        _PopupInfoRow(
                          icon: LucideIcons.cog,
                          label: 'OS',
                          value: d.osVersion,
                          isDark: isDark,
                        ),
                        const SizedBox(height: 6),
                        _PopupInfoRow(
                          icon: LucideIcons.tag,
                          label: S.of(context).shellAppVersion,
                          value: d.versionCode != null
                              ? '${d.appVersion}(${d.versionCode})'
                              : d.appVersion,
                          isDark: isDark,
                        ),
                        if (widget.sdkVersion case final sdk?) ...[
                          const SizedBox(height: 6),
                          _PopupInfoRow(
                            icon: LucideIcons.box,
                            label: 'SDK',
                            value: 'v$sdk',
                            isDark: isDark,
                          ),
                        ],
                        // Arrow pointing down
                        const SizedBox(height: 4),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _PopupInfoRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final bool isDark;

  const _PopupInfoRow({
    required this.icon,
    required this.label,
    required this.value,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 11, color: isDark ? Colors.white24 : Colors.black26),
        const SizedBox(width: 6),
        SizedBox(
          width: 72,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 10,
              color: ColorTokens.mutedText(context),
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w500,
              color: isDark ? Colors.white70 : Colors.black54,
            ),
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.right,
          ),
        ),
      ],
    );
  }
}

// ---- Platform helpers ----

String _platformLabel(String platform) {
  switch (platform.toLowerCase()) {
    case 'flutter':
      return 'Flutter';
    case 'react_native':
    case 'reactnative':
      return 'React Native';
    case 'android':
      return 'Android';
    case 'ios':
      return 'iOS';
    default:
      return platform;
  }
}
