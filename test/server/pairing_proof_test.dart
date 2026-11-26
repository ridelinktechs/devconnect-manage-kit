import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:devconnect_manage_tool/server/protocol/pairing_proof.dart';

// The shared vectors every SDK checks too (protocol v2 §1).
void main() {
  test('the proof is HMAC-SHA256 of nonce:machineId keyed by the code', () {
    expect(
      pairingProof(
        'K7QM-2PXA',
        '3f9a1c0d5e7b2a4c6d8e0f1a2b3c4d5e',
        '6b1f0c2e-9a4d-4e7b-8c3a-2d1e0f9b8a7c',
      ),
      '290e84307398c1ded20cbc494b73574a9d3cf8f7216530bdd26c7baff0b0b0a0',
    );
    expect(
      pairingProof('123456', 'abc', 'def'),
      '12e8879bca7a402f43d44f46ade0d9a75becd52cc87c786dcec2dd131e6e6994',
    );
  });

  test('SHA-256 matches the vector', () {
    expect(
      sha256.convert(utf8.encode('abc')).toString(),
      'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
    );
  });
}
