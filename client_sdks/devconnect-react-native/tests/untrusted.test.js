const test = require('node:test');
const assert = require('node:assert/strict');
const Module = require('node:module');
const { fromDesktop, hello } = require('./helpers.js');

const opened = [];
const originalLoad = Module._load;
Module._load = function (request, parent, isMain) {
  if (request === 'react-native') {
    return { Platform: { OS: 'ios', Version: '18.2', constants: {} }, NativeModules: {}, Linking: { openURL: async (url) => { opened.push(url); } } };
  }
  return originalLoad.call(this, request, parent, isMain);
};

class FakeSocket {
  constructor(url) { this.url = url; this.sent = []; FakeSocket.last = this; }
  send(json) { this.sent.push(JSON.parse(json)); }
  close() {}
}
global.WebSocket = FakeSocket;
global.fetch = async () => new Response('{}', { headers: { 'content-type': 'application/json', 'x-auth-token': 'issued', etag: '1' } });
global.__DEV__ = true;

const { DevConnect } = require('../dist/client.js');

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
let socket;
test.before(async () => {
  await DevConnect.init({
    appName: 'LanTest', host: '192.168.1.60', enabled: true,
    autoInterceptFetch: true, autoInterceptXHR: false, autoInterceptConsole: false,
    autoPerformance: false, autoMemoryLeak: false, autoBenchmark: false, autoError: false,
  });
  socket = FakeSocket.last;
  hello(socket);
});
test.after(() => { DevConnect.disconnect(); Module._load = originalLoad; });

test('a desktop on the LAN without pairing gets every command refused as not_paired, and nothing run', async () => {
  assert.equal(socket.sent[0].payload.trust, 'none');
  let cleared = false;
  DevConnect.registerStorage('kv', { getAll: () => ({}), set() {}, remove() {}, clear: () => { cleared = true; } });
  fromDesktop(socket, 'server:storage:clear', {}, { id: 'u1', correlationId: 'u1' });
  fromDesktop(socket, 'server:open_url', { url: 'myapp://pay' }, { id: 'u2' });
  fromDesktop(socket, 'server:something_new', {}, { id: 'u3', correlationId: 'u3' });
  fromDesktop(socket, 'server:ping', { t: 7 });
  await sleep(10);
  const rejected = socket.sent.filter((m) => m.type === 'client:command_rejected');
  assert.deepEqual(rejected.map((m) => [m.correlationId, m.payload]), [
    ['u1', { command: 'server:storage:clear', reason: 'not_paired' }],
    ['u2', { command: 'server:open_url', reason: 'not_paired' }],
    ['u3', { command: 'server:something_new', reason: 'not_paired' }],
  ]);
  assert.equal(cleared, false);
  assert.deepEqual(opened, []);
  assert.deepEqual(socket.sent.find((m) => m.type === 'client:pong').payload, { t: 7 });
});

test('...and sees credential headers masked in network events', async () => {
  await fetch('https://api.example.com/me', {
    headers: { Authorization: 'Bearer secret', 'X-Api-Key': 'k', Cookie: 'sid=1', Accept: 'application/json' },
  });
  await sleep(20);
  const start = socket.sent.find((m) => m.type === 'client:network:request_start').payload;
  assert.deepEqual(start.requestHeaders, {
    authorization: '[REDACTED]', 'x-api-key': '[REDACTED]', cookie: '[REDACTED]', accept: 'application/json',
  });
  const complete = socket.sent.find((m) => m.type === 'client:network:request_complete').payload;
  assert.equal(complete.responseHeaders['x-auth-token'], '[REDACTED]');
  assert.equal(complete.responseHeaders.etag, '1');
});
