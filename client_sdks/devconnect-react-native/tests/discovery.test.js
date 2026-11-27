const test = require('node:test');
const assert = require('node:assert/strict');
const Module = require('node:module');
const { EventEmitter } = require('node:events');

// A real device on Wi-Fi: Metro serves the bundle from the dev machine's IP.
let udp = null;
const originalLoad = Module._load;
Module._load = function (request, parent, isMain) {
  if (request === 'react-native') {
    return {
      Platform: { OS: 'ios', Version: '18.2', constants: {} },
      NativeModules: { SourceCode: { scriptURL: 'http://192.168.7.20:8081/index.bundle?platform=ios' } },
    };
  }
  if (request === 'react-native-udp') {
    if (!udp) throw new Error('not installed');
    return udp;
  }
  return originalLoad.call(this, request, parent, isMain);
};

/** What answers `GET http://host:9090/`, by host; anything else refuses the connection. */
let answers = {};
let inFlight = 0;
let maxInFlight = 0;
const probed = [];
global.XMLHttpRequest = class {
  open(method, url) { this.url = url; }
  send() {
    const host = new URL(this.url).hostname;
    probed.push(host);
    maxInFlight = Math.max(maxInFlight, ++inFlight);
    setTimeout(() => {
      inFlight--;
      const body = answers[host];
      if (body === undefined) return this.onerror?.();
      this.responseText = typeof body === 'string' ? body : JSON.stringify(body);
      this.onload?.();
    }, 1);
  }
  abort() {}
};

const { autoDetectHost, saveHostCache } = require('../dist/core/hostDiscovery.js');
const desktop = (machineId) => ({ app: 'DevConnect Manage Tool', version: '2.0.0', machineId, connections: 0 });
const never = () => false;

test.after(() => { Module._load = originalLoad; });

test('a host is taken only when GET / answers as a DevConnect desktop, not for an open port', async () => {
  answers = { localhost: { app: 'some other server' }, '10.0.2.2': desktop('emulator-host') };
  assert.equal(await autoDetectHost(9090, never), '10.0.2.2');
});

test('the device\'s own /24 is scanned, 32 probes at a time, skipping a desktop that failed the pairing check', async () => {
  answers = { '192.168.7.20': '<html>Metro</html>', '192.168.7.42': desktop('stranger'), '192.168.7.200': desktop('mine') };
  probed.length = 0;
  maxInFlight = 0;
  const host = await autoDetectHost(9090, (h, machineId) => machineId === 'stranger');
  assert.equal(host, '192.168.7.200');
  assert.ok(maxInFlight <= 32, `${maxInFlight} probes at once`);
  assert.ok(probed.every((h) => /^192\.168\.7\.\d+$|^localhost$|^10\.0\.[23]\.2$|^127\.0\.0\.1$/.test(h)));
});

test('nothing found: null, so the last host is kept', async () => {
  answers = {};
  assert.equal(await autoDetectHost(9090, never), null);
});

test('with react-native-udp, the beacon of the machine connected to last wins', async () => {
  const sockets = [];
  udp = {
    createSocket() {
      const socket = new EventEmitter();
      socket.bind = (port) => { socket.port = port; };
      socket.close = () => { socket.closed = true; };
      sockets.push(socket);
      return socket;
    },
  };
  // Last session's desktop ('mine') has a new IP: the cached one no longer answers.
  await saveHostCache('192.168.7.99', 'mine');
  answers = {};
  const found = autoDetectHost(9090, never);
  await new Promise((resolve) => setTimeout(resolve, 50)); // the cached host and local probes fail first
  const [socket] = sockets;
  assert.equal(socket.port, 41234);
  const beacon = (machineId, port = 9090) => Buffer.from(JSON.stringify({ type: 'devconnect_beacon', port, machineId, app: 'DevConnect Manage Tool' }));
  socket.emit('message', beacon('mine', 9999), { address: '192.168.7.5' }); // another port: not ours
  socket.emit('message', beacon('colleague'), { address: '192.168.7.6' });
  socket.emit('message', beacon('mine'), { address: '192.168.7.7' });
  assert.equal(await found, '192.168.7.7');
  assert.equal(socket.closed, true);
});
