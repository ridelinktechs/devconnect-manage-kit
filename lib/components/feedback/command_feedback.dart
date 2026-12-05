import 'package:flutter/widgets.dart';

import '../../core/utils/ui/toast_utils.dart';
import '../../l10n/generated/app_localizations.dart';
import '../../server/ws_message_handler.dart';

/// Why an app refused a command, in words; `reason` as the SDK sent it.
String rejectionText(S loc, String? reason) => switch (reason) {
  'not_paired' => loc.commonRejectNotPaired,
  'unsupported' => loc.commonRejectUnsupported,
  'no_handler' => loc.commonRejectNoHandler,
  'body_unavailable' => loc.commonRejectBodyUnavailable,
  final r? when r.startsWith('error: ') => r.substring(7),
  null || '' => loc.commonRejectNoReason,
  final r => r,
};

/// A one-line status for a command's [result]; null while it waits.
String? commandStatusLabel(S loc, CommandResult? result) =>
    switch (result?.status) {
      null => null,
      CommandStatus.acked || CommandStatus.result => loc.breakpointSyncLive,
      CommandStatus.timedOut => loc.commonNoAnswerOlderSdk,
      CommandStatus.rejected => loc.commonRefused(
        (result!.reason ?? '').startsWith('error')
            ? loc.protocolError
            : '${result.reason?.replaceAll('_', ' ')}',
      ),
    };

/// Toasts how the app answered a command: [done] when it applied it, its
/// reason when it refused, and that it was sent unconfirmed on a timeout
/// (apps on older SDKs never answer).
void showCommandResult(
  BuildContext context,
  CommandResult result, {
  required String done,
  String? subtitle,
}) {
  if (!context.mounted) return;
  final loc = S.of(context);
  switch (result.status) {
    case CommandStatus.acked || CommandStatus.result:
      showSuccessToast(context, message: done, subtitle: subtitle);
    case CommandStatus.rejected:
      showErrorToast(
        context,
        message: loc.commonRefusedToastTitle,
        error: rejectionText(loc, result.reason),
      );
    case CommandStatus.timedOut:
      showInfoToast(
        context,
        message: loc.commonSentNoAnswer,
        subtitle: loc.commonOlderSdkNeverConfirm,
      );
  }
}
