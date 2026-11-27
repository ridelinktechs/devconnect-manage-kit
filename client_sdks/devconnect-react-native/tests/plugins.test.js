const test = require('node:test');
const assert = require('node:assert/strict');
const Module = require('node:module');

const originalLoad = Module._load;
Module._load = function (request, parent, isMain) {
  if (request === 'react-native') {
    return { Platform: { OS: 'ios', Version: 'test', constants: {} }, NativeModules: {}, AppState: { addEventListener: () => ({ remove() {} }) } };
  }
  return originalLoad.call(this, request, parent, isMain);
};
test.after(() => { Module._load = originalLoad; });

const { DevConnect } = require('../dist/client.js');
const { startMemoryLeakDetector, stopMemoryLeakDetector } = require('../dist/plugins/performance/memoryLeakDetector.js');
const { DevConnectEncryptedStorage } = require('../dist/reporters/storage/encryptedStorageReporter.js');

test('a timer leak is reported once per level, not every check; stop() puts the timers back', async () => {
  const leaks = [];
  DevConnect.reportMemoryLeak = (leak) => leaks.push(leak);
  const realSetTimeout = globalThis.setTimeout;
  startMemoryLeakDetector({ checkInterval: 20 });
  assert.notEqual(globalThis.setTimeout, realSetTimeout);
  const ids = Array.from({ length: 60 }, () => setTimeout(() => {}, 60_000));
  await new Promise((resolve) => setTimeout(resolve, 100)); // several checks
  assert.deepEqual(leaks.map((l) => [l.leakType, l.severity]), [['undisposed_timer', 'warning']]);
  ids.forEach((id) => clearTimeout(id));
  stopMemoryLeakDetector();
  assert.equal(globalThis.setTimeout, realSetTimeout);
});

test('encrypted storage values are reported masked, reads included', async () => {
  const ops = [];
  DevConnect.reportStorageOperation = (op) => ops.push(op);
  const store = new Map();
  const storage = {
    getItem: async (k) => store.get(k) ?? null,
    setItem: async (k, v) => { store.set(k, v); },
    removeItem: async (k) => { store.delete(k); },
    clear: async () => { store.clear(); },
  };
  DevConnectEncryptedStorage.patchInPlace(storage);
  await storage.setItem('token', 'secret');
  assert.equal(await storage.getItem('token'), 'secret'); // the app still gets the value
  assert.equal(await storage.getItem('missing'), null);
  assert.deepEqual(ops.map((op) => [op.operation, op.value]), [['write', '***'], ['read', '***'], ['read', null]]);
});
