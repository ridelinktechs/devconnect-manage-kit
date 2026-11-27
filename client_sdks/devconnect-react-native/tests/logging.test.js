const test = require('node:test');
const assert = require('node:assert/strict');
const Module = require('node:module');
const { hello } = require('./helpers.js');

// RN's own rejection tracking in dev: its handler logs the rejection with console.error.
const rnHandled = [];
const rnRejectionOptions = {
  allRejections: true,
  onUnhandled: (id, rejection) => { rnHandled.push(id); console.error(`Uncaught (in promise, id: ${id})`, rejection); },
  onHandled: () => {},
};
let tracker = null;
global.HermesInternal = { hasPromise: () => true, enablePromiseRejectionTracker: (options) => { tracker = options; } };

const originalLoad = Module._load;
Module._load = function (request, parent, isMain) {
  if (request === 'react-native') return { Platform: { OS: 'web', Version: 'test', constants: {} }, NativeModules: {} };
  if (request === 'react-native/Libraries/promiseRejectionTrackingOptions') return { default: rnRejectionOptions };
  return originalLoad.call(this, request, parent, isMain);
};

class FakeSocket {
  constructor() { this.sent = []; FakeSocket.last = this; }
  send(json) { this.sent.push(JSON.parse(json)); }
  close() {}
}
global.WebSocket = FakeSocket;
global.__DEV__ = true;

// The app's console: recorded instead of printed.
const realConsole = { ...console };
for (const m of ['log', 'info', 'warn', 'error', 'debug']) console[m] = () => {};

const { DevConnect } = require('../dist/client.js');
const { devConnectTransport, winstonDevConnectTransport } = require('../dist/interceptors/logging/logLibraryPlugins.js');

let socket;
test.before(async () => {
  await DevConnect.init({
    appName: 'LoggingTest', host: '127.0.0.1', enabled: true,
    autoInterceptFetch: false, autoInterceptXHR: false, autoInterceptConsole: true,
    autoPerformance: false, autoMemoryLeak: false, autoBenchmark: false, autoError: true,
  });
  socket = FakeSocket.last;
  hello(socket);
});
test.after(() => { DevConnect.disconnect(); Object.assign(console, realConsole); Module._load = originalLoad; });

const logs = () => socket.sent.filter((m) => m.type === 'client:log').map((m) => m.payload);
const errors = () => socket.sent.filter((m) => m.type === 'client:error').map((m) => m.payload);

test('console metadata is a plain object or nothing; an Error is { name, message, stack }', () => {
  const from = logs().length;
  console.log([1, 2, 3]);
  console.log({ a: 1 });
  console.log(new Date(0));
  const boom = new Error('boom');
  console.log(boom);
  console.warn('failed:', new Error('boom2'));
  const [array, object, date, error, warn] = logs().slice(from);
  assert.equal(array.metadata, undefined);
  assert.deepEqual(object.metadata, { a: 1 });
  assert.equal(date.metadata, undefined);
  assert.equal(error.message, 'Error: boom');
  assert.deepEqual(error.metadata, { name: 'Error', message: 'boom', stack: boom.stack });
  assert.equal(error.stackTrace, boom.stack);
  assert.equal(warn.message, 'failed: Error: boom2');
  assert.match(warn.stackTrace, /boom2/);
});

test('only the SDK\'s own [DevConnect] lines are left out, not every line mentioning it', () => {
  const from = logs().length;
  console.log('Connected to DevConnect');
  console.log('[DevConnect] internal');
  console.log('responseType is blob');
  assert.deepEqual(logs().slice(from).map((p) => p.message), ['Connected to DevConnect', 'responseType is blob']);
});

test('log libraries send metadata only as an object', () => {
  const from = logs().length;
  devConnectTransport({ msg: 'two args', rawMsg: ['two args', { a: 1 }], level: { severity: 1, text: 'info' } });
  devConnectTransport({ msg: { a: 1 }, rawMsg: [{ a: 1 }], level: { severity: 1, text: 'info' } });
  winstonDevConnectTransport.log({ level: 'info', message: 'w', metadata: 'not an object' }, () => {});
  assert.deepEqual(logs().slice(from).map((p) => p.metadata), [undefined, { a: 1 }, undefined]);
});

test('an unhandled rejection is reported once, with its stack, and still reaches RN\'s own handler', () => {
  assert.ok(tracker, 'the rejection tracker was installed');
  const from = errors().length;
  const lost = new Error('lost');
  tracker.onUnhandled(7, lost);
  const reported = errors().slice(from);
  assert.equal(reported.length, 1);
  assert.equal(reported[0].source, 'unhandledrejection');
  assert.equal(reported[0].message, 'Unhandled promise rejection: Error: lost');
  assert.equal(reported[0].stackTrace, lost.stack);
  assert.equal(typeof reported[0].deviceInfo, 'string');
  assert.deepEqual(rnHandled, [7]);
});
