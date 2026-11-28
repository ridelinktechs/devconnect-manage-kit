import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/providers/app_version_provider.dart';
import '../../../../core/utils/files/save_file.dart';
import '../../../../core/utils/ui/toast_utils.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../../models/disconnected_session.dart';
import '../../provider/last_connected_providers.dart';

/// `<app>-<device>-<yyyyMMdd-HHmmss>.devconnect.json`.
String sessionFileName(DisconnectedSession session) {
  String part(String s) => s
      .replaceAll(RegExp(r'[^A-Za-z0-9._]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  final d = session.deviceInfo;
  final time = DateFormat('yyyyMMdd-HHmmss').format(session.savedAt);
  return '${part(d.appName)}-${part(d.deviceName)}-$time.devconnect.json';
}

/// Asks where to save [session] and writes it there as a session file.
Future<void> exportSession(
  BuildContext context,
  WidgetRef ref,
  DisconnectedSession session,
) async {
  final desktopVersion = ref.read(appVersionProvider).value ?? '';
  final String content;
  try {
    content = await Isolate.run(
      () => jsonEncode(session.toJson(desktopVersion: desktopVersion)),
    );
  } catch (e) {
    if (context.mounted) {
      showErrorToast(
        context,
        message: S.of(context).historyExportFailed,
        error: '$e',
      );
    }
    return;
  }
  if (!context.mounted) return;
  await saveTextFile(
    context,
    suggestedName: sessionFileName(session),
    typeLabel: S.of(context).historySessionFileType,
    extension: 'json',
    content: content,
  );
}

/// Asks for a session file and adds it to History; returns the session,
/// or null when cancelled or the file isn't one (the toast says why).
Future<DisconnectedSession?> importSession(
  BuildContext context,
  WidgetRef ref,
) async {
  final file = await openFile(
    acceptedTypeGroups: [
      XTypeGroup(
        label: S.of(context).historySessionFileType,
        extensions: const ['json'],
      ),
    ],
  );
  if (file == null) return null;
  final DisconnectedSession session;
  try {
    session = await readSessionFile(file.path);
  } catch (e) {
    if (context.mounted) {
      showErrorToast(
        context,
        message: S.of(context).historyImportFailed(file.name),
        error: e is FormatException ? e.message : '$e',
      );
    }
    return null;
  }
  ref.read(lastConnectedProvider.notifier).add(session);
  if (context.mounted) {
    showSuccessToast(context, message: S.of(context).historySessionImported, subtitle: file.name);
  }
  return session;
}

/// The session file at [path], as an imported session. Throws a
/// [FormatException] saying what's wrong when it isn't one.
Future<DisconnectedSession> readSessionFile(String path) async {
  if (await File(path).length() > historyMaxBytes) {
    throw const FormatException('The file is over History\'s 200 MB limit');
  }
  return Isolate.run(
    () async => DisconnectedSession.fromJson(
      jsonDecode(await File(path).readAsString()),
      imported: true,
    ),
  );
}
