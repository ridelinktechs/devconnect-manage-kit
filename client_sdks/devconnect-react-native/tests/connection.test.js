const test = require('node:test');
const assert = require('node:assert/strict');
const Module = require('node:module');
const { CAPABILITIES, fromDesktop, hello } = require('./helpers.js');

// An app with AsyncStorage that already keeps this install's id.
const storage = new Map([['__dc_install_id', 'stored-install-id-1234']]);
const originalLoad = Module._load;
Module._load = function (request, parent, isMain) {
  if (request === 'react-native') {
    return { Platform: { OS: 'ios', Version: '18.2', constants: {} }, NativeModules: { PlatformConstants: { interfaceIdiom: 'phone' } } };
  }
  if (request === '@react-native-async-storage/async-storage') {
    return {
      default: {
        getItem: async (key) => storage.get(key) ?? null,
        setItem: async (key, value) => { storage.set(key, value); },
        removeItem: async (key) => { storage.delete(key); },
      },
    };
  }
  return originalLoad.call(this, request, parent, isMain);
};

class FakeSocket {
  constructor(url) { this.url = url; this.sent = []; this.closed = false; FakeSocket.all.push(this); }
  send(json) { this.sent.push(JSON.parse(json)); }
  close() { this.closed = true; }
}
FakeSocket.all = [];
global.WebSocket = FakeSocket;
// Discovery would probe hosts over XHR: count any attempt.
let probes = 0;
global.XMLHttpRequest = class { constructor() { probes++; } };
global.__DEV__ = true;

const { DevConnect } = require('../dist/client.js');
const { enqueue } = require('../dist/core/connection.js');

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
const sentOf = (socket, type) => socket.sent.filter((m) => m.type === type);
let dc;

test.before(async () => {
  DevConnect.safeSend('client:log', { level: 'info', message: 'before init' });
  const init = DevConnect.init({
    appName: 'ConnectionTest', host: '127.0.0.1', enabled: true,
    autoInterceptFetch: false, autoInterceptXHR: false, autoInterceptConsole: false,
    autoPerformance: false, autoMemoryLeak: false, autoBenchmark: false, autoError: false,
  });
  DevConnect.log('during init');
  dc = await init;
});
test.after(() => { DevConnect.disconnect(); Module._load = originalLoad; });

test('the device id is the one this install keeps, also on what was queued before it loaded', () => {
  const socket = FakeSocket.all[0];
  assert.equal(socket.url, 'ws://127.0.0.1:9090');
  assert.equal(socket.sent.length, 0); // nothing before the desktop's hello
  hello(socket);
  const [handshake] = socket.sent;
  assert.equal(handshake.type, 'client:handshake');
  assert.equal(handshake.payload.deviceInfo.deviceId, 'stored-install-id-1234');
  assert.equal(handshake.payload.deviceInfo.deviceName, 'iPhone (stor)');
  assert.match(handshake.payload.nonce, /^[0-9a-f]{32}$/);
  assert.deepEqual(handshake.payload.capabilities, CAPABILITIES);
  assert.equal(handshake.payload.trust, 'loopback');
  assert.deepEqual(sentOf(socket, 'client:log').map((m) => m.payload.message), ['before init', 'during init']);
  assert.ok(socket.sent.every((m) => m.deviceId === 'stored-install-id-1234'));
  assert.equal(DevConnect.isConnected(), true);
});

test('every command is answered with its correlationId: a result, an ack or a rejection', async () => {
  const socket = FakeSocket.all[0];
  const reply = (cid) => socket.sent.filter((m) => m.correlationId === cid).map((m) => [m.type, m.payload]);
  fromDesktop(socket, 'server:network:throttle', { latencyMs: 0 }, { id: 'c1', correlationId: 'c1' });
  fromDesktop(socket, 'server:state:restore', { state: {} }, { id: 'c2' }); // a desktop that sets no correlationId
  fromDesktop(socket, 'server:custom:command', { command: 'missing' }, { id: 'c3', correlationId: 'c3' });
  DevConnect.registerCommand('double', (n) => n * 2);
  fromDesktop(socket, 'server:custom:command', { command: 'double', args: 21 }, { id: 'c4', correlationId: 'c4' });
  fromDesktop(socket, 'server:breakpoint:resume', { hitId: 'gone', action: 'continue' }, { id: 'c5', correlationId: 'c5' });
  fromDesktop(socket, 'server:mock_rules_update', { rules: 'nope' }, { id: 'c6', correlationId: 'c6' });
  fromDesktop(socket, 'server:storage:write', { storageType: 'none', key: 'a', value: 1 }, { id: 'c7', correlationId: 'c7' });
  const store = { a: 0 };
  DevConnect.registerStorage('kv', { getAll: () => ({ ...store }), set: (k, v) => { store[k] = v; }, remove() {}, clear() {} });
  fromDesktop(socket, 'server:storage:write', { storageType: 'kv', key: 'a', value: 1 }, { id: 'c8', correlationId: 'c8' });
  fromDesktop(socket, 'server:dev_menu', {}, { id: 'c9', correlationId: 'c9' });
  await sleep(10);
  assert.deepEqual(reply('c1'), [['client:command_ack', { command: 'server:network:throttle' }]]);
  assert.deepEqual(reply('c2'), [['client:command_rejected', { command: 'server:state:restore', reason: 'no_handler' }]]);
  assert.deepEqual(reply('c3'), [['client:command_rejected', { command: 'server:custom:command', reason: 'no_handler' }]]);
  assert.deepEqual(reply('c4'), [['client:custom:command_result', { command: 'double', result: 42 }]]);
  assert.equal(reply('c5')[0][0], 'client:command_rejected');
  assert.match(reply('c6')[0][1].reason, /^error: /);
  assert.deepEqual(reply('c7'), [['client:command_rejected', { command: 'server:storage:write', reason: 'no_handler' }]]);
  assert.deepEqual(reply('c8'), [
    ['client:storage:all_data', { storageType: 'kv', entries: { a: 1 } }],
    ['client:command_ack', { command: 'server:storage:write' }],
  ]);
  assert.deepEqual(reply('c9'), [['client:command_rejected', { command: 'server:dev_menu', reason: 'unsupported' }]]);
});

test('a ping is answered with a pong', () => {
  const socket = FakeSocket.all[0];
  fromDesktop(socket, 'server:ping', { t: 123 });
  assert.deepEqual(sentOf(socket, 'client:pong').at(-1).payload, { t: 123 });
});

test('a desktop gone silent past 3 heartbeats is dropped; the manual host is reconnected, with no discovery', async () => {
  const first = FakeSocket.all.at(-1);
  hello(first); // once per socket: ignored
  fromDesktop(first, 'server:handshake_ack', { sessionId: 's', deviceId: 'stored-install-id-1234', heartbeatMs: 20 });
  await sleep(500);
  assert.equal(first.closed, false); // checked at most once a second, whatever the desktop says
  await sleep(700);
  assert.equal(first.closed, true);
  assert.equal(DevConnect.isConnected(), false);
  await sleep(1400); // backoff: 1 s ±20 %
  const second = FakeSocket.all.at(-1);
  assert.notEqual(second, first);
  assert.equal(second.url, 'ws://127.0.0.1:9090');
  assert.equal(dc.config.host, '127.0.0.1');
  assert.equal(dc.config.auto, false);
  assert.equal(probes, 0);
});

test('a desktop older than 1.1 never acks chunks: it gets a big message whole', () => {
  const socket = FakeSocket.all.at(-1);
  hello(socket, { version: '1.0.6', capabilities: undefined, machineId: undefined });
  dc.send('client:log', { message: 'z'.repeat(300 * 1024) });
  assert.equal(sentOf(socket, 'client:chunk').length, 0);
  assert.equal(sentOf(socket, 'client:log').at(-1).payload.message.length, 300 * 1024);
});

test('the offline queue keeps the newest messages: 1000 at most, 5 MB at most', () => {
  const fake = { messageQueue: [], _queueBytes: 0 };
  for (let i = 0; i < 1500; i++) enqueue(fake, `{"m":${i}}`);
  assert.equal(fake.messageQueue.length, 1000);
  assert.equal(fake.messageQueue[0], '{"m":500}');
  const big = 'b'.repeat(300 * 1024);
  for (let i = 0; i < 30; i++) enqueue(fake, big);
  assert.ok(fake._queueBytes <= 5 * 1024 * 1024);
  assert.equal(fake._queueBytes, fake.messageQueue.reduce((n, m) => n + m.length, 0));
  assert.equal(fake.messageQueue.at(-1), big);
  assert.equal(fake.messageQueue.length, 17);
});

test('disconnect() stays disconnected: no reconnect, nothing queued', async () => {
  const count = FakeSocket.all.length;
  const socket = FakeSocket.all.at(-1);
  DevConnect.disconnect();
  socket.onclose?.(); // a close event after it changes nothing
  DevConnect.log('after disconnect');
  await sleep(1500);
  assert.equal(FakeSocket.all.length, count);
  assert.equal(socket.closed, true);
  assert.equal(dc.messageQueue.length, 0);
  assert.equal(DevConnect.isListening(), false);
});
