import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/color_tokens.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../../models/network/network_entry.dart';
import '../../provider/network_providers.dart';

/// What the detail header says about [entry]'s capture: a tag when the
/// SDK cut a body, and which request it replays, as a link to that one.
class EntryNotes extends ConsumerWidget {
  final NetworkEntry entry;

  const EntryNotes({super.key, required this.entry});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final replayOf = entry.replayOf;
    final original = replayOf == null
        ? null
        : ref.watch(
            networkEntriesProvider.select(
              (all) => all
                  .where(
                    (e) =>
                        e.deviceId == entry.deviceId &&
                        e.id != entry.id &&
                        (e.requestId ?? e.id) == replayOf,
                  )
                  .lastOrNull,
            ),
          );
    final small = TextStyle(
      fontSize: 10.5,
      fontWeight: FontWeight.w600,
      color: ColorTokens.mutedText(context),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (entry.bodyTruncated)
          Tooltip(
            message:
                S.of(context).networkTruncatedHint,
            child: Container(
              margin: const EdgeInsets.only(right: 8),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: ColorTokens.warning.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                S.of(context).networkTruncated,
                style: small.copyWith(color: ColorTokens.warning, fontSize: 9),
              ),
            ),
          ),
        if (replayOf != null)
          Flexible(
            child: original == null
                ? Text(
                    S.of(context).networkReplayOf(replayOf),
                    style: small,
                    overflow: TextOverflow.ellipsis,
                  )
                : InkWell(
                    onTap: () => ref
                        .read(selectedNetworkIdProvider.notifier)
                        .set(original.id),
                    child: Text(
                      S.of(context).networkReplayOf('${original.method.toUpperCase()} ${Uri.tryParse(original.url)?.path ?? original.url}'),
                      overflow: TextOverflow.ellipsis,
                      style: small.copyWith(
                        color: ColorTokens.primary,
                        decoration: TextDecoration.underline,
                        decorationColor: ColorTokens.primary,
                      ),
                    ),
                  ),
          ),
      ],
    );
  }
}
