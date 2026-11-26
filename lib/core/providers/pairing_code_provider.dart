import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../preferences/app_preferences.dart';

/// Look-alike characters (0/O, 1/I/L) left out.
const _alphabet = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';

/// A fresh `XXXX-XXXX` pairing code.
String generatePairingCode() {
  final random = Random.secure();
  String part() => String.fromCharCodes([
    for (var i = 0; i < 4; i++)
      _alphabet.codeUnitAt(random.nextInt(_alphabet.length)),
  ]);
  return '${part()}-${part()}';
}

/// The code apps on other machines pair with, created on first use and
/// saved under the prefs key `pairingCode`.
final pairingCodeProvider = NotifierProvider<PairingCodeNotifier, String>(
  PairingCodeNotifier.new,
);

class PairingCodeNotifier extends Notifier<String> {
  static const _key = 'pairingCode';

  @override
  String build() {
    final saved = AppPreferences().get<String>(_key);
    return saved != null && saved.isNotEmpty ? saved : _save();
  }

  /// Replaces the code; apps paired with the old one must be updated.
  void regenerate() => state = _save();

  String _save() {
    final code = generatePairingCode();
    AppPreferences().set(_key, code);
    return code;
  }
}
