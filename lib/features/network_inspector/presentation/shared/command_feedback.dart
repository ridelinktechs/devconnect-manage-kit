import 'package:flutter/widgets.dart';

import '../../../../core/utils/ui/toast_utils.dart';
import '../../../../server/ws_message_handler.dart';

/// Why an app refused a command, in words; `reason` as the SDK sent it.
String rejectionText(String? reason) => switch (reason) {
  'not_paired' =>
    'Not paired: add the pairing code to DevConnect.init on this device',
  'unsupported' => "This SDK doesn't support it",
  'no_handler' => 'The app has nothing set up to handle it',
  'body_unavailable' =>
    "The app no longer has this request's exact body: use Edit & resend",
  final r? when r.startsWith('error: ') => r.substring(7),
  null || '' => 'No reason given',
  final r => r,
};

/// A one-line status for a command's [result]; null while it waits.
String? commandStatusLabel(CommandResult? result) => switch (result?.status) {
  null => null,
  CommandStatus.acked || CommandStatus.result => 'live',
  CommandStatus.timedOut => 'no answer (older SDK?)',
  CommandStatus.rejected =>
    'refused: ${(result!.reason ?? '').startsWith('error') ? 'error' : result.reason?.replaceAll('_', ' ')}',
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
  switch (result.status) {
    case CommandStatus.acked || CommandStatus.result:
      showSuccessToast(context, message: done, subtitle: subtitle);
    case CommandStatus.rejected:
      showErrorToast(
        context,
        message: 'The app refused it',
        error: rejectionText(result.reason),
      );
    case CommandStatus.timedOut:
      showInfoToast(
        context,
        message: 'Sent, no answer from the app',
        subtitle: 'Apps on an older SDK never confirm',
      );
  }
}
