const test = require('node:test');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const Module = require('node:module');
const { fromDesktop, hello } = require('./helpers.js');

const originalLoad = Module._load;
Module._load = function (request, parent, isMain) {
  if (request === 'react-native') return { Platform: { OS: 'android', Version: 34, constants: { Model: 'Pixel 8' } }, NativeModules: {} };
  return originalLoad.call(this, request, parent, isMain);
};

class FakeSocket {
  constructor(url) { this.url = url; this.sent = []; this.closed = false; FakeSocket.all.push(this); }
  send(json) { this.sent.push(JSON.parse(json)); }
  close() { this.closed = true; }
}
FakeSocket.all = [];
global.WebSocket = FakeSocket;
global.__DEV__ = true;

const warnings = [];
const realWarn = console.warn;
console.warn = (...args) => warnings.push(args.join(' '));

const { DevConnect } = require('../dist/client.js');

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
/** What a desktop that knows the code answers to the handshake. */
const proofFor = (code, nonce, machineId) => crypto.createHmac('sha256', code).update(`${nonce}:${machineId}`).digest('hex');

test.before(async () => {
  await DevConnect.init({
    appName: 'PairingTest', host: '192.168.1.50', enabled: true, pairingCode: ' k7qm-2pxa ',
    autoInterceptFetch: false, autoInterceptXHR: false, autoInterceptConsole: false,
    autoPerformance: false, autoMemoryLeak: false, autoBenchmark: false, autoError: false,
  });
});
test.after(() => { DevConnect.disconnect(); console.warn = realWarn; Module._load = originalLoad; });

test('with a pairing code, only the handshake goes out until the desktop proves it knows the code', () => {
  const socket = FakeSocket.all[0];
  DevConnect.log('not for strangers');
  hello(socket, { machineId: 'stranger' });
  assert.deepEqual(socket.sent.map((m) => m.type), ['client:handshake']);
  const { payload } = socket.sent[0];
  assert.equal(payload.trust, 'pairing');
  assert.equal(payload.deviceInfo.deviceName, `Pixel 8 (${payload.deviceInfo.deviceId.slice(0, 4)})`);
  fromDesktop(socket, 'server:ping', { t: 1 }); // no pong before the proof either
  fromDesktop(socket, 'server:handshake_ack', { sessionId: 's', deviceId: 'x', pairingProof: proofFor('WRONG-CODE', payload.nonce, 'stranger') });
  assert.deepEqual(socket.sent.map((m) => m.type), ['client:handshake']);
  assert.equal(socket.closed, true);
  assert.deepEqual(warnings, ['DevConnect: 192.168.1.50 failed the pairing check']);
});

test('a desktop that failed the check is skipped for the rest of the process', async () => {
  await sleep(1400);
  const socket = FakeSocket.all[1];
  hello(socket, { machineId: 'stranger' });
  assert.equal(socket.sent.length, 0);
  assert.equal(socket.closed, true);
  assert.equal(warnings.length, 1);
});

test('the right proof (code trimmed and upper-cased) lets the queue out and the desktop\'s commands in', async () => {
  await sleep(2800); // second backoff step: 2 s ±20 %
  const socket = FakeSocket.all[2];
  hello(socket, { machineId: 'my-desktop' });
  const { payload } = socket.sent[0];
  fromDesktop(socket, 'server:handshake_ack', { sessionId: 's', deviceId: 'x', pairingProof: proofFor('K7QM-2PXA', payload.nonce, 'my-desktop') });
  assert.equal(DevConnect.isConnected(), true);
  assert.ok(socket.sent.some((m) => m.type === 'client:log' && m.payload.message === 'not for strangers'));
  fromDesktop(socket, 'server:network:throttle', {}, { id: 'p1', correlationId: 'p1' });
  assert.equal(socket.sent.at(-1).type, 'client:command_ack');
});
