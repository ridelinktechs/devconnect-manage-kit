const test = require('node:test');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');

const { hex, hmacSha256Hex, safeEqual, sha256, utf8, randomHex } = require('../dist/core/hash.js');
const { truncateUtf8, utf8Length } = require('../dist/core/util.js');

test('protocol-v2 test vectors', () => {
  assert.equal(
    hmacSha256Hex('K7QM-2PXA', '3f9a1c0d5e7b2a4c6d8e0f1a2b3c4d5e:6b1f0c2e-9a4d-4e7b-8c3a-2d1e0f9b8a7c'),
    '290e84307398c1ded20cbc494b73574a9d3cf8f7216530bdd26c7baff0b0b0a0',
  );
  assert.equal(hmacSha256Hex('123456', 'abc:def'), '12e8879bca7a402f43d44f46ade0d9a75becd52cc87c786dcec2dd131e6e6994');
  assert.equal(hex(sha256(utf8('abc'))), 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
});

test('SHA-256 and HMAC match node:crypto across block boundaries, long keys and non-ASCII', () => {
  for (const length of [0, 1, 55, 56, 63, 64, 65, 119, 120, 1000]) {
    const input = 'é😀x'.repeat(length).slice(0, length);
    assert.equal(hex(sha256(utf8(input))), crypto.createHash('sha256').update(input).digest('hex'), `length ${length}`);
  }
  const key = 'k'.repeat(100);
  assert.equal(hmacSha256Hex(key, 'msg'), crypto.createHmac('sha256', key).update('msg').digest('hex'));
});

test('UTF-8 encoding, length and truncation agree with Buffer (lone surrogates as U+FFFD)', () => {
  for (const s of ['', 'abc', 'ß', '€', '😀', 'a😀b', '\ud800', 'x\udc00y']) {
    assert.deepEqual(Buffer.from(utf8(s)), Buffer.from(s), JSON.stringify(s));
    assert.equal(utf8Length(s), Buffer.byteLength(s), JSON.stringify(s));
  }
  assert.equal(truncateUtf8('abc', 3), null);
  assert.equal(truncateUtf8('abcd', 3), 'abc');
  assert.equal(truncateUtf8('a😀', 4), 'a'); // the pair isn't split
  assert.equal(truncateUtf8('ßß', 3), 'ß');
});

test('safeEqual and randomHex', () => {
  assert.equal(safeEqual('abc', 'abc'), true);
  assert.equal(safeEqual('abc', 'abd'), false);
  assert.equal(safeEqual('abc', 'ab'), false);
  assert.match(randomHex(16), /^[0-9a-f]{32}$/);
  assert.notEqual(randomHex(16), randomHex(16));
});
