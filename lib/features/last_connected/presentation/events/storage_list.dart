import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../components/feedback/empty_state.dart';
import '../../../../core/theme/chrome_palette.dart';
import '../../../../core/theme/color_tokens.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../../models/storage/storage_entry.dart';

class StorageList extends StatelessWidget {
  final List<StorageEntry> entries;
  final ScrollController? controller;

  const StorageList({super.key, required this.entries, this.controller});

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) {
      return EmptyState(
        icon: LucideIcons.database,
        title: S.of(context).historyNoStorageOps,
      );
    }
    return ListView.builder(
      controller: controller,
      itemCount: entries.length,
      itemBuilder: (context, index) {
        final e = entries[entries.length - 1 - index];
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final time = DateFormat(
          'HH:mm:ss.SSS',
        ).format(DateTime.fromMillisecondsSinceEpoch(e.timestamp));

        Color opColor;
        switch (e.operation.toLowerCase()) {
          case 'write':
            opColor = ColorTokens.success;
            break;
          case 'delete':
          case 'clear':
            opColor = ColorTokens.error;
            break;
          default:
            opColor = ColorTokens.info;
        }

        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.04)
                    : Colors.black.withValues(alpha: 0.05),
              ),
            ),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 80,
                child: Text(
                  time,
                  style: chromeMono(
                    context,
                    size: 9,
                    color: ColorTokens.mutedText(context),
                    weight: FontWeight.w400,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: opColor.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  e.operation.toUpperCase(),
                  style: TextStyle(
                    fontSize: 8,
                    fontWeight: FontWeight.w800,
                    color: opColor,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  e.key,
                  style: chromeMono(
                    context,
                    size: 11,
                    color: isDark ? Colors.white : Colors.black87,
                    weight: FontWeight.w400,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text(
                e.storageType.name,
                style: TextStyle(fontSize: 9, color: ColorTokens.mutedText(context)),
              ),
            ],
          ),
        );
      },
    );
  }
}
