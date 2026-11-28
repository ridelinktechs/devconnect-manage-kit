import 'package:devconnect_manage_tool/components/feedback/command_feedback.dart';
import 'package:devconnect_manage_tool/l10n/generated/app_localizations.dart';
import 'package:devconnect_manage_tool/server/command_tracker.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final en = lookupS(const Locale('en'));
  final fr = lookupS(const Locale('fr'));

  test('a refusal reads in the language it is asked for', () {
    expect(rejectionText(en, 'not_paired'), startsWith('Not paired'));
    expect(rejectionText(en, 'not_paired'), contains('DevConnect.start'));
    expect(rejectionText(fr, 'not_paired'), startsWith('Non appairé'));
    expect(rejectionText(en, null), 'No reason given');
    expect(rejectionText(en, 'error: boom'), 'boom');
    expect(rejectionText(en, 'odd_reason'), 'odd_reason');
  });

  test('a command status label says live, refused or unanswered', () {
    expect(commandStatusLabel(en, null), isNull);
    expect(
      commandStatusLabel(en, CommandResult(CommandStatus.acked)),
      'live',
    );
    expect(
      commandStatusLabel(
        en,
        CommandResult(CommandStatus.rejected, reason: 'no_handler'),
      ),
      'refused: no handler',
    );
    expect(
      commandStatusLabel(
        en,
        CommandResult(CommandStatus.rejected, reason: 'error: x'),
      ),
      'refused: error',
    );
    expect(
      commandStatusLabel(fr, CommandResult(CommandStatus.timedOut)),
      startsWith('pas de réponse'),
    );
  });
}
