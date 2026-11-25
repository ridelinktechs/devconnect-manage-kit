import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// What this SDK implements of protocol v2, sent in `client:handshake`.
const clientCapabilities = [
  'heartbeat',
  'pairing',
  'correlation',
  'ack',
  'breakpoints',
  'chunk',
];

/// Hosts that reach the desktop on this machine (adb reverse included).
const _loopbackHosts = {
  'localhost',
  '127.0.0.1',
  '::1',
  '10.0.2.2',
  '10.0.3.2'
};

/// Headers whose values an untrusted session never sees.
const _secretHeaders = {
  'authorization',
  'proxy-authorization',
  'cookie',
  'set-cookie',
  'x-api-key',
  'x-auth-token',
};

final _random = Random.secure();

bool isLoopbackHost(String host) => _loopbackHosts.contains(host.toLowerCase());

/// A pairing code as typed, trimmed and upper-cased; null when empty.
String? normalizePairingCode(String? code) {
  final normalized = code?.trim().toUpperCase();
  return normalized == null || normalized.isEmpty ? null : normalized;
}

/// 32 lowercase hex characters, fresh for each connection.
String newNonce() => [
      for (var i = 0; i < 16; i++)
        _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ].join();

/// Lowercase hex HMAC-SHA256 of `nonce:machineId`, keyed by the pairing code.
String pairingProof(String code, String nonce, String machineId) =>
    Hmac(sha256, utf8.encode(code))
        .convert(utf8.encode('$nonce:$machineId'))
        .toString();

/// Compares two proofs in time independent of where they differ.
bool proofMatches(String a, String b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
  }
  return diff == 0;
}

/// [payload] with credential header values replaced by `[REDACTED]`.
Map<String, dynamic> redactHeaders(Map<String, dynamic> payload) => {
      ...payload,
      for (final key in const ['requestHeaders', 'responseHeaders'])
        if (payload[key] case final Map headers)
          key: {
            for (final MapEntry(:key, :value) in headers.entries)
              '$key': _secretHeaders.contains('$key'.toLowerCase())
                  ? '[REDACTED]'
                  : value,
          },
    };

/// Wait before reconnect attempt [attempt] (0 first): 1 s doubling up to
/// 30 s, ±20 %.
Duration reconnectDelay(int attempt, [Random? random]) {
  final seconds = min(30, 1 << min(attempt, 5));
  final jitter = 0.8 + (random ?? _random).nextDouble() * 0.4;
  return Duration(milliseconds: (seconds * 1000 * jitter).round());
}
