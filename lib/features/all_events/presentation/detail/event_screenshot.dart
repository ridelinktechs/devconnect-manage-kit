import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../components/misc/status_badge.dart';
import '../../../../components/text/text_component.dart';
import '../../../../components/viewers/json_viewer.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/chrome_palette.dart';
import '../../../../core/theme/color_tokens.dart';
import '../../../../core/theme/theme_provider.dart';
import '../../../../core/utils/code/code_generator.dart';
import '../../../../core/utils/format/duration_format.dart';
import '../../../../core/utils/network/network_url_formatter.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../../models/log/log_entry.dart';
import '../../../../models/network/network_entry.dart';
import '../../../../models/state/state_change.dart';
import '../../../../models/storage/storage_entry.dart';
import '../../../../server/providers/server_providers.dart';
import '../../provider/all_events_provider.dart';
import '../network/headers_view.dart';
import '../shared/code_block.dart';
import '../shared/error_block.dart';
import '../shared/info_row.dart';
import '../shared/op_badge.dart';
import '../shared/section_label.dart';
import '../shared/tag_chip.dart';
import '../shared/type_badge.dart';
import 'diff_row.dart';
import 'network_detail.dart';

/// Full screenshot of [event]; [jsonMode] shows network bodies as pretty JSON.
class EventScreenshot extends StatelessWidget {
  final UnifiedEvent event;
  final bool isDark;
  final bool jsonMode;

  const EventScreenshot({
    super.key,
    required this.event,
    required this.isDark,
    required this.jsonMode,
  });

  @override
  Widget build(BuildContext context) => _buildScreenshotWidget(context, isDark);

  /// Builds the full detail widget for screenshot (no scroll constraints).
  Widget _buildScreenshotWidget(BuildContext context, bool isDark) {
    final time = DateFormat(
      'yyyy-MM-dd HH:mm:ss.SSS',
    ).format(DateTime.fromMillisecondsSinceEpoch(event.timestamp));

    Color typeColor;
    IconData typeIcon;
    String typeLabel;
    switch (event.type) {
      case EventType.log:
        typeColor = ColorTokens.logInfo;
        typeIcon = LucideIcons.terminal;
        typeLabel = S.of(context).logDetail;
        break;
      case EventType.network:
        typeColor = ColorTokens.success;
        typeIcon = LucideIcons.globe;
        typeLabel = S.of(context).networkDetail;
        break;
      case EventType.state:
        typeColor = ColorTokens.secondary;
        typeIcon = LucideIcons.layers;
        typeLabel = S.of(context).stateDetail;
        break;
      case EventType.storage:
        typeColor = ColorTokens.warning;
        typeIcon = LucideIcons.database;
        typeLabel = S.of(context).storageDetail;
        break;
      case EventType.display:
        typeColor = const Color(0xFF9B59B6);
        typeIcon = LucideIcons.monitor;
        typeLabel = S.of(context).displayDetail;
        break;
      case EventType.asyncOp:
        typeColor = const Color(0xFFE67E22);
        typeIcon = LucideIcons.zap;
        typeLabel = S.of(context).asyncOperation;
        break;
      case EventType.error:
        typeColor = Colors.red;
        typeIcon = LucideIcons.alertTriangle;
        typeLabel = S.of(context).errorDetail;
        break;
    }

    return Container(
      color: isDark ? ColorTokens.darkSurface : ColorTokens.lightSurface,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: isDark ? ColorTokens.darkBackground : Colors.white,
            ),
            child: Row(
              children: [
                Icon(typeIcon, size: 14, color: typeColor),
                const SizedBox(width: 8),
                TextComponent(
                  typeLabel,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: typeColor,
                  ),
                ),
                const Spacer(),
                TextComponent(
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
          const Divider(height: 1),
          _buildScreenshotContent(context, isDark),
        ],
      ),
    );
  }

  /// Content for screenshot — no SingleChildScrollView, no Expanded.
  /// Tabbed views are rendered as stacked sections.
  Widget _buildScreenshotContent(BuildContext context, bool isDark) {
    switch (event.type) {
      case EventType.log:
        if (event.rawData is LogEntry) {
          return _logScreenshot(context, event.rawData as LogEntry, isDark);
        }
        return _fallbackScreenshot(context, event, isDark);
      case EventType.network:
        if (event.rawData is NetworkEntry) {
          return _networkScreenshot(context, event.rawData as NetworkEntry, isDark);
        }
        return _fallbackScreenshot(context, event, isDark);
      case EventType.state:
        if (event.rawData is StateChange) {
          return _stateScreenshot(context, event.rawData as StateChange, isDark);
        }
        return _fallbackScreenshot(context, event, isDark);
      case EventType.storage:
        if (event.rawData is StorageEntry) {
          return _storageScreenshot(
            context,
            event.rawData as StorageEntry,
            isDark,
          );
        }
        return _fallbackScreenshot(context, event, isDark);
      case EventType.display:
      case EventType.asyncOp:
      case EventType.error:
        return _fallbackScreenshot(context, event, isDark);
    }
  }

  Widget _logScreenshot(BuildContext context, LogEntry entry, bool isDark) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              LogLevelBadge(level: entry.level.name),
              if (entry.tag != null) ...[
                const SizedBox(width: 8),
                TagChip(entry.tag!),
              ],
            ],
          ),
          const SizedBox(height: 16),
          SectionLabel(S.of(context).message),
          const SizedBox(height: 6),
          CodeBlock(text: entry.message, isDark: isDark),
          if (entry.metadata != null && entry.metadata!.isNotEmpty) ...[
            const SizedBox(height: 16),
            SectionLabel(S.of(context).metadata),
            const SizedBox(height: 6),
            JsonViewer(data: entry.metadata, initiallyExpanded: true),
          ],
          if (entry.stackTrace != null) ...[
            const SizedBox(height: 16),
            SectionLabel(S.of(context).stackTrace),
            const SizedBox(height: 6),
            ErrorBlock(text: entry.stackTrace!, isDark: isDark),
          ],
        ],
      ),
    );
  }

  Widget _networkScreenshot(BuildContext context, NetworkEntry entry, bool isDark) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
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
          child: Row(
            children: [
              HttpMethodBadge(method: entry.method),
              const SizedBox(width: 8),
              if (entry.isComplete) ...[
                StatusBadge(statusCode: entry.statusCode),
                const SizedBox(width: 8),
              ],
              Expanded(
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
                ),
              ),
            ],
          ),
        ),
        if (entry.duration != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: TimingBar(duration: entry.duration!),
          ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionLabel(S.of(context).requestHeaders.toUpperCase()),
              const SizedBox(height: 8),
              HeaderTable(headers: entry.requestHeaders, isScreenshot: true),
              const SizedBox(height: 20),
              SectionLabel(S.of(context).responseHeaders.toUpperCase()),
              const SizedBox(height: 8),
              HeaderTable(headers: entry.responseHeaders, isScreenshot: true),
            ],
          ),
        ),
        const Divider(height: 1),
        if (entry.requestBody != null)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SectionLabel(S.of(context).requestBody.toUpperCase()),
                const SizedBox(height: 8),
                if (jsonMode ||
                    !(entry.requestBody is Map || entry.requestBody is List))
                  JsonPrettyViewer(data: entry.requestBody)
                else
                  JsonViewer(data: entry.requestBody, initiallyExpanded: true),
              ],
            ),
          ),
        if (entry.requestBody != null) const Divider(height: 1),
        if (entry.responseBody != null)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SectionLabel(S.of(context).responseBody.toUpperCase()),
                const SizedBox(height: 8),
                if (jsonMode ||
                    !(entry.responseBody is Map || entry.responseBody is List))
                  JsonPrettyViewer(data: entry.responseBody)
                else
                  JsonViewer(data: entry.responseBody, initiallyExpanded: true),
              ],
            ),
          ),
        if (entry.responseBody != null) const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionLabel(S.of(context).timing.toUpperCase()),
              const SizedBox(height: 8),
              InfoRow(
                S.of(context).startTime,
                DateFormat(
                  'yyyy-MM-dd HH:mm:ss.SSS',
                ).format(DateTime.fromMillisecondsSinceEpoch(entry.startTime)),
              ),
              if (entry.endTime != null)
                InfoRow(
                  S.of(context).endTime,
                  DateFormat(
                    'yyyy-MM-dd HH:mm:ss.SSS',
                  ).format(DateTime.fromMillisecondsSinceEpoch(entry.endTime!)),
                ),
              if (entry.duration != null)
                InfoRow(S.of(context).duration, formatDuration(entry.duration!)),
              if (entry.error != null) ...[
                const SizedBox(height: 12),
                SectionLabel(S.of(context).error),
                const SizedBox(height: 6),
                ErrorBlock(text: entry.error!, isDark: isDark),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _stateScreenshot(BuildContext context, StateChange entry, bool isDark) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              TagChip(entry.stateManagerType, color: ColorTokens.secondary),
              const SizedBox(width: 8),
              Expanded(
                child: TextComponent(
                  entry.actionName,
                  style: chromeMono(
                    context,
                    size: 12,
                    color: ChromePalette.of(context).text,
                    weight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        if (entry.diff.isNotEmpty)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SectionLabel(S.of(context).diff.toUpperCase()),
                const SizedBox(height: 8),
                ...entry.diff.map((d) => DiffRow(diff: d)),
              ],
            ),
          ),
        if (entry.diff.isNotEmpty) const Divider(height: 1),
        if (entry.previousState.isNotEmpty)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SectionLabel(S.of(context).eventsPreviousState.toUpperCase()),
                const SizedBox(height: 8),
                JsonViewer(data: entry.previousState, initiallyExpanded: true),
              ],
            ),
          ),
        if (entry.previousState.isNotEmpty) const Divider(height: 1),
        if (entry.nextState.isNotEmpty)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SectionLabel(S.of(context).eventsNextState.toUpperCase()),
                const SizedBox(height: 8),
                JsonViewer(data: entry.nextState, initiallyExpanded: true),
              ],
            ),
          ),
      ],
    );
  }

  Widget _storageScreenshot(
    BuildContext context,
    StorageEntry entry,
    bool isDark,
  ) {
    Color opColorFor(StorageEntry e) {
      switch (e.operation.toLowerCase()) {
        case 'write':
          return const Color(0xFF34D399);
        case 'read':
          return const Color(0xFF60A5FA);
        case 'delete':
        case 'clear':
          return const Color(0xFFF87171);
        default:
          return const Color(0xFFFBBF24);
      }
    }

    final devices = ProviderScope.containerOf(
      context,
      listen: false,
    ).read(connectedDevicesProvider);
    final platform =
        devices
            .where((d) => d.deviceId == entry.deviceId)
            .map((d) => d.platform)
            .firstOrNull ??
        'react_native';
    final codeLang = CodeGenerator.langForPlatform(platform);
    final codeLabel = CodeGenerator.labelFor(codeLang);

    final mode = ProviderScope.containerOf(
      context,
      listen: false,
    ).read(bodyViewModeProvider);

    final labelColor = isDark ? Colors.grey.shade500 : Colors.grey.shade600;
    final dividerColor = isDark
        ? Colors.white.withValues(alpha: 0.06)
        : Colors.black.withValues(alpha: 0.06);

    String formatShape() {
      final v = entry.value;
      if (v == null) return 'null';
      if (v is Map) {
        return S.of(context).eventsShapeMapKeys(v.length);
      }
      if (v is List) {
        return S.of(context).eventsShapeListItems(v.length);
      }
      if (v is String) {
        if (v.isEmpty) return S.of(context).eventsShapeEmptyString;
        final t = v.trim();
        if ((t.startsWith('{') && t.endsWith('}')) ||
            (t.startsWith('[') && t.endsWith(']'))) {
          return S.of(context).eventsShapeJsonString;
        }
        return 'String';
      }
      return v.runtimeType.toString();
    }

    String formatSize() {
      final raw = entry.value is String
          ? entry.value as String
          : const JsonEncoder.withIndent('  ').convert(entry.value);
      return AppConstants.formatBytes(raw.length);
    }

    dynamic parseJson() {
      final v = entry.value;
      if (v is! String) return null;
      try {
        final p = jsonDecode(v);
        if (p is Map || p is List) return p;
      } catch (_) {}
      return null;
    }

    dynamic displayValue() {
      final v = entry.value;
      if (v is Map || v is List) return v;
      return parseJson() ?? v;
    }

    bool isJsonLike() {
      final v = entry.value;
      if (v is Map || v is List) return true;
      return parseJson() != null;
    }

    Widget buildValueWidget() {
      if (!isJsonLike()) {
        return CodeBlock(text: '${entry.value}', isDark: isDark);
      }
      final value = displayValue();
      return switch (mode) {
        BodyViewMode.tree => JsonViewer(data: value, initiallyExpanded: true),
        BodyViewMode.json => JsonPrettyViewer(data: value),
        BodyViewMode.code => CodeViewer(
          generated: CodeGenerator.generate(value, codeLang),
          lang: codeLang,
          languageLabel: codeLabel,
        ),
      };
    }

    final monoPrimary = chromeMono(
      context,
      size: 13,
      color: isDark ? const Color(0xFFE8E8E8) : const Color(0xFF1A1A1A),
      weight: FontWeight.w400,
    ).copyWith(height: 1.5);
    final monoSecondary = chromeMono(
      context,
      size: 11,
      color: labelColor,
      weight: FontWeight.w400,
    ).copyWith(height: 1.5);
    final metaLabelStyle = TextStyle(
      fontSize: 10,
      fontWeight: FontWeight.w700,
      letterSpacing: 1.2,
      color: labelColor,
    );

    Widget metaCell(String label, String value, TextStyle valueStyle) =>
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextComponent(label, style: metaLabelStyle),
            const SizedBox(height: 4),
            TextComponent(value, style: valueStyle),
          ],
        );

    return Container(
      color: isDark ? ColorTokens.darkSurface : ColorTokens.lightSurface,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                OpBadge(label: entry.operation, color: opColorFor(entry)),
                const SizedBox(width: 8),
                TypeBadge(label: entry.storageType.name),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextComponent(S.of(context).metadata.toUpperCase(), style: metaLabelStyle),
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: metaCell(
                        S.of(context).eventsShape.toUpperCase(),
                        formatShape(),
                        monoPrimary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: metaCell(
                        S.of(context).eventsSize.toUpperCase(),
                        formatSize(),
                        monoPrimary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: metaCell(
                        S.of(context).eventsDevice.toUpperCase(),
                        entry.deviceId,
                        monoSecondary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: metaCell(
                        S.of(context).eventsCaptured.toUpperCase(),
                        DateFormat('HH:mm:ss.SSS').format(
                          DateTime.fromMillisecondsSinceEpoch(entry.timestamp),
                        ),
                        monoPrimary,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 0),
            child: Container(height: 1, color: dividerColor),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SectionLabel(S.of(context).storageKvKey),
                const SizedBox(height: 6),
                CodeBlock(text: entry.key, isDark: isDark),
              ],
            ),
          ),
          if (entry.value != null) ...[
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SectionLabel(S.of(context).storageKvValue),
                  const SizedBox(height: 6),
                  buildValueWidget(),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _fallbackScreenshot(BuildContext context, UnifiedEvent event, bool isDark) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionLabel(S.of(context).eventsFieldTitle),
          const SizedBox(height: 6),
          CodeBlock(text: event.title, isDark: isDark),
          const SizedBox(height: 16),
          SectionLabel(S.of(context).details),
          const SizedBox(height: 6),
          CodeBlock(
            text: eventSubtitle(S.of(context), event),
            isDark: isDark,
          ),
          if (event.rawData != null) ...[
            const SizedBox(height: 16),
            SectionLabel(S.of(context).eventsRawData),
            const SizedBox(height: 6),
            if (event.rawData is Map || event.rawData is List)
              JsonViewer(data: event.rawData, initiallyExpanded: true)
            else
              CodeBlock(text: '${event.rawData}', isDark: isDark),
          ],
        ],
      ),
    );
  }
}
