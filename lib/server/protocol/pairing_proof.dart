import 'dart:convert';

import 'package:crypto/crypto.dart';

/// Lowercase hex HMAC-SHA256 of `nonce:machineId` keyed by [pairingCode]:
/// shows an SDK that this desktop knows the code it was given.
String pairingProof(String pairingCode, String nonce, String machineId) => Hmac(
  sha256,
  utf8.encode(pairingCode),
).convert(utf8.encode('$nonce:$machineId')).toString();
