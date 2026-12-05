const test = require('node:test');
const assert = require('node:assert/strict');
const Module = require('node:module');
const { types } = require('node:util');
const { fromDesktop, hello } = require('./helpers.js');

const originalLoad = Module._load;
Module._load = function (request, parent, isMain) {
  if (request === 'react-native') return { Platform: { OS: 'ios', Version: '18.2', constants: {} }, NativeModules: {} };
  return originalLoad.call(this, request, parent, isMain);
};

class FakeSocket {
  constructor() { this.sent = []; FakeSocket.last = this; }
  send(json) { this.sent.push(JSON.parse(json)); }
  close() {}
}
global.WebSocket = FakeSocket;

/** React Native's XMLHttpRequest, as far as DevConnect relies on it. */
class RNXHR {
  constructor() {
    this.listeners = {};
    this.readyState = 0;
    this.status = 0;
    this.responseType = '';
    this._response = '';
    this._headers = {};
    this.sent = false;
  }
  open(method, url) {
    if (this.readyState !== 0) throw new Error('Cannot open, already sending');
    this.method = method;
    this.url = url;
    this._aborted = false;
    this.setReadyState(1);
  }
  setRequestHeader(name, value) {
    if (this.readyState !== 1) throw new Error('Request has not been opened');
    this._headers[name.toLowerCase()] = String(value);
  }
  send(body) {
    if (this.readyState !== 1 || this.sent) throw new Error('Request has not been opened');
    this.sent = true;
    this.body = body;
  }
  abort() {
    // An unsent request is reset without events (RN's own abort).
    this._aborted = true;
    if (this.sent && this.readyState !== 4) this.setReadyState(4);
    Object.assign(this, { readyState: 0, _headers: {}, responseType: '', sent: false });
  }
  get responseText() { return this.readyState < 3 ? '' : this._response; }
  getAllResponseHeaders() {
    return this.responseHeaders ? Object.entries(this.responseHeaders).map(([k, v]) => `${k}: ${v}`).join('\r\n') : null;
  }
  setResponseHeaders(headers) { this.responseHeaders = headers || null; }
  setReadyState(state) {
    this.readyState = state;
    this.dispatch('readystatechange');
    if (state === 4) {
      this.dispatch(this._aborted ? 'abort' : this._hasError ? 'error' : 'load');
      this.dispatch('loadend');
    }
  }
  addEventListener(type, listener) { (this.listeners[type] ??= []).push(listener); }
  removeEventListener(type, listener) { this.listeners[type] = (this.listeners[type] ?? []).filter((l) => l !== listener); }
  dispatch(type) {
    for (const listener of [...(this.listeners[type] ?? [])]) listener({ type });
    this[`on${type}`]?.({ type });
  }
  /** The network answering the sent request. */
  respond(status, headers, body) {
    this.status = status;
    this.setResponseHeaders(headers);
    this.readyState = 3;
    this._response = body;
    this.setReadyState(4);
  }
}
Object.assign(RNXHR, { UNSENT: 0, OPENED: 1, DONE: 4 });
Object.assign(RNXHR.prototype, { UNSENT: 0, OPENED: 1, DONE: 4 });
global.XMLHttpRequest = RNXHR;

/** React Native's FormData: append and getParts, no entries(). */
class RNFormData {
  constructor() { this._parts = []; }
  append(key, value) { this._parts.push([key, value]); }
  getParts() {
    return this._parts.map(([name, value]) =>
      typeof value === 'object' ? { ...value, headers: {}, fieldName: name } : { string: String(value), headers: {}, fieldName: name });
  }
}
global.FormData = RNFormData;

const calls = [];
let respond = () => new Response('ok', { headers: { 'content-type': 'text/plain' } });
global.fetch = async (input, init) => {
  calls.push({ input, init });
  return respond(input, init);
};
global.__DEV__ = true;

const { DevConnect } = require('../dist/client.js');

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
let socket;
const sent = (type) => socket.sent.filter((m) => m.type === type).map((m) => m.payload);
const desktop = (type, payload, id) => fromDesktop(socket, type, payload, id ? { id, correlationId: id } : {});
const replyTo = (id) => socket.sent.find((m) => m.correlationId === id);

test.before(async () => {
  await DevConnect.init({
    appName: 'NetworkFeatures', host: '127.0.0.1', enabled: true, breakpointTimeoutMs: 100,
    autoInterceptFetch: true, autoInterceptXHR: true, autoInterceptConsole: false,
    autoPerformance: false, autoMemoryLeak: false, autoBenchmark: false, autoError: false,
  });
  socket = FakeSocket.last;
  hello(socket);
});
test.after(() => { DevConnect.disconnect(); Module._load = originalLoad; });

function xhrRequest(method, url, body, headers = {}) {
  const xhr = new XMLHttpRequest();
  const events = [];
  xhr.onload = () => events.push(['load', xhr.status, xhr.responseText]);
  xhr.onerror = () => events.push(['error']);
  xhr.open(method, url);
  for (const [k, v] of Object.entries(headers)) xhr.setRequestHeader(k, v);
  xhr.send(body);
  return { xhr, events };
}

test('a multipart upload (RN FormData: no entries()) goes out, summarised for the desktop', async () => {
  const form = new FormData();
  form.append('title', 'Holiday');
  form.append('photo', { uri: 'file:///a.jpg', name: 'a.jpg', type: 'image/jpeg' });
  const res = await fetch('https://example.com/upload', { method: 'POST', body: form });
  assert.equal(res.status, 200);
  assert.equal(calls.at(-1).init.body, form);
  const { xhr } = xhrRequest('POST', 'https://example.com/xhr-upload', form);
  assert.equal(xhr.body, form);
  const summary = { title: 'Holiday', _files: [{ key: 'photo', filename: 'a.jpg', type: 'image/jpeg', size: undefined }], _contentType: 'multipart/form-data' };
  for (const url of ['https://example.com/upload', 'https://example.com/xhr-upload']) {
    const start = sent('client:network:request_start').find((p) => p.url === url);
    assert.deepEqual(JSON.parse(JSON.stringify(start.requestBody)), JSON.parse(JSON.stringify(summary)));
    assert.equal(start.bodyReplayable, false);
  }
  const broken = new FormData();
  broken.getParts = () => { throw new Error('boom'); };
  await assert.doesNotReject(fetch('https://example.com/upload2', { method: 'POST', body: broken }));
});

test('the patched XMLHttpRequest keeps the real statics and prototype', () => {
  assert.equal(XMLHttpRequest.DONE, 4);
  assert.equal(XMLHttpRequest.OPENED, 1);
  assert.equal(XMLHttpRequest.prototype, RNXHR.prototype);
  const xhr = new XMLHttpRequest();
  assert.ok(xhr instanceof XMLHttpRequest);
  RNXHR.prototype.addedLater = () => 'seen';
  assert.equal(new XMLHttpRequest().addedLater(), 'seen');
});

test('the caller\'s init is only read: frozen works, shared stays untouched', async () => {
  const frozen = Object.freeze({ method: 'POST', headers: Object.freeze({ a: '1' }), body: 'x' });
  await assert.doesNotReject(fetch('https://example.com/frozen', frozen));
  assert.equal(calls.at(-1).init, frozen);
  const shared = { headers: { a: '1' } };
  for (let i = 0; i < 3; i++) await fetch('https://example.com/shared', shared);
  assert.deepEqual(Object.keys(shared), ['headers']);
  assert.equal(types.isProxy(shared.headers), false);
  assert.deepEqual(sent('client:network:request_start').at(-1).requestHeaders, { a: '1' });
});

test('replay: unedited resends the cached original; edited sends exactly the payload; tagged replayOf', async () => {
  await fetch('https://api.example.com/orders', { method: 'POST', headers: { Authorization: 'Bearer t' }, body: '{"qty":1}' });
  const original = sent('client:network:request_start').at(-1);
  desktop('server:network:replay', { requestId: original.requestId, method: 'POST', url: original.url, headers: { authorization: '[REDACTED]' }, body: { qty: 1 } }, 'r1');
  await sleep(5);
  assert.deepEqual(calls.at(-1).init, { method: 'POST', headers: { authorization: 'Bearer t' }, body: '{"qty":1}' });
  assert.equal(sent('client:network:request_start').at(-1).replayOf, original.requestId);
  assert.equal(replyTo('r1').type, 'client:command_ack');

  desktop('server:network:replay', { requestId: original.requestId, method: 'put', url: 'https://api.example.com/orders/2', headers: { 'x-a': '1' }, body: '{"qty":5}', edited: true }, 'r2');
  await sleep(5);
  assert.equal(calls.at(-1).input, 'https://api.example.com/orders/2');
  assert.deepEqual(calls.at(-1).init, { method: 'PUT', headers: { 'x-a': '1' }, body: '{"qty":5}' });

  desktop('server:network:replay', { requestId: 'from-another-launch', method: 'POST', url: 'https://api.example.com/upload', body: '<2048 bytes>' }, 'r3');
  assert.deepEqual(replyTo('r3').payload, { command: 'server:network:replay', reason: 'body_unavailable' });
});

test('fetch breakpoints: hold, continue with edits, abort, and a timeout that lets the request go unchanged', async () => {
  desktop('server:breakpoints:update', { rules: [
    { id: 'b1', enabled: true, method: 'POST', urlPattern: '/orders$', stage: 'request' },
    { id: 'b2', enabled: true, method: '*', urlPattern: '/profile', stage: 'response' },
    { id: 'off', enabled: false, method: '*', urlPattern: '.', stage: 'both' },
  ] }, 'b0');
  assert.equal(replyTo('b0').type, 'client:command_ack');

  const before = calls.length;
  const edited = fetch('https://api.example.com/orders', { method: 'POST', headers: { a: '1' }, body: '{"qty":1}' });
  const hit = sent('client:breakpoint:hit').at(-1);
  assert.equal(hit.ruleId, 'b1');
  assert.equal(hit.stage, 'request');
  assert.deepEqual(hit.request, { method: 'POST', url: 'https://api.example.com/orders', headers: { a: '1' }, body: '{"qty":1}' });
  assert.equal(calls.length, before); // held
  desktop('server:breakpoint:resume', { hitId: hit.hitId, action: 'continue', request: { body: '{"qty":2}', headers: { b: '2' } } }, 'b1');
  await edited;
  assert.equal(replyTo('b1').type, 'client:command_ack');
  assert.deepEqual(calls.at(-1).init, { method: 'POST', headers: { b: '2' }, body: '{"qty":2}' });

  const aborted = fetch('https://api.example.com/orders', { method: 'POST', body: '{}' });
  const abortHit = sent('client:breakpoint:hit').at(-1);
  desktop('server:breakpoint:resume', { hitId: abortHit.hitId, action: 'abort' });
  await assert.rejects(aborted, /Aborted by DevConnect breakpoint/);
  const abortedEvent = sent('client:network:request_complete').find((p) => p.requestId === abortHit.requestId);
  assert.equal(abortedEvent.error, 'Aborted by DevConnect breakpoint');

  const waited = fetch('https://api.example.com/orders', { method: 'POST', body: 'late' });
  const lateHit = sent('client:breakpoint:hit').at(-1);
  await waited; // breakpointTimeoutMs: 100
  assert.equal(calls.at(-1).init.body, 'late');
  assert.deepEqual(sent('client:breakpoint:timeout').at(-1), { hitId: lateHit.hitId });

  respond = () => new Response('{"name":"Ada"}', { status: 200, headers: { 'content-type': 'application/json' } });
  const profile = fetch('https://api.example.com/profile');
  await sleep(5);
  const responseHit = sent('client:breakpoint:hit').at(-1);
  assert.equal(responseHit.stage, 'response');
  assert.deepEqual(responseHit.response.body, '{"name":"Ada"}');
  desktop('server:breakpoint:resume', { hitId: responseHit.hitId, action: 'continue', response: { status: 201, body: '{"name":"Bob"}' } });
  const res = await profile;
  assert.equal(res.status, 201);
  assert.equal(await res.text(), '{"name":"Bob"}');
  respond = () => new Response('ok', { headers: { 'content-type': 'text/plain' } });
});

test('XHR breakpoints: an edited request is reopened and sent as edited; abort fails it; responses can be edited', async () => {
  desktop('server:breakpoints:update', { rules: [
    { id: 'x1', enabled: true, method: '*', urlPattern: '/xhr-orders', stage: 'request' },
    { id: 'x2', enabled: true, method: 'GET', urlPattern: '/xhr-profile', stage: 'response' },
  ] });
  const { xhr } = xhrRequest('POST', 'https://api.example.com/xhr-orders', 'one', { 'X-A': '1' });
  assert.equal(xhr.sent, false);
  const hit = sent('client:breakpoint:hit').at(-1);
  assert.deepEqual(hit.request.headers, { 'X-A': '1' });
  desktop('server:breakpoint:resume', { hitId: hit.hitId, action: 'continue', request: { method: 'PUT', url: 'https://api.example.com/xhr-orders/9', headers: { 'x-b': '2' }, body: 'two' } });
  await sleep(1);
  assert.deepEqual([xhr.sent, xhr.method, xhr.url, xhr.body, xhr._headers], [true, 'PUT', 'https://api.example.com/xhr-orders/9', 'two', { 'x-b': '2' }]);

  const failed = xhrRequest('POST', 'https://api.example.com/xhr-orders', 'x');
  desktop('server:breakpoint:resume', { hitId: sent('client:breakpoint:hit').at(-1).hitId, action: 'abort' });
  await sleep(1);
  assert.deepEqual(failed.events, [['error']]);
  assert.equal(failed.xhr.sent, false);
  assert.equal(sent('client:network:request_complete').at(-1).error, 'Aborted by DevConnect breakpoint');

  const { xhr: profile, events } = xhrRequest('GET', 'https://api.example.com/xhr-profile');
  profile.respond(200, { 'content-type': 'application/json' }, '{"name":"Ada"}');
  assert.deepEqual(events, []); // the app hears nothing until the desktop answers
  const responseHit = sent('client:breakpoint:hit').at(-1);
  assert.deepEqual(responseHit.response, { status: 200, headers: { 'content-type': 'application/json' }, body: '{"name":"Ada"}' });
  desktop('server:breakpoint:resume', { hitId: responseHit.hitId, action: 'continue', response: { status: 202, body: '{"name":"Cy"}' } });
  await sleep(1);
  assert.deepEqual(events, [['load', 202, '{"name":"Cy"}']]);
  desktop('server:breakpoints:update', { rules: [] });
});

test('mock rules answer XHR too; throttle and offline apply to mocked fetches', async () => {
  desktop('server:mock_rules_update', { rules: [{
    id: 'm1', enabled: true, match: { method: 'GET', url: '/mocked$' },
    response: { status: 418, headers: { 'content-type': 'text/plain' }, body: 'teapot' },
  }] });
  const { xhr, events } = xhrRequest('GET', 'https://api.example.com/mocked');
  await sleep(5);
  assert.equal(xhr.sent, false); // the network never saw it
  assert.deepEqual(events, [['load', 418, 'teapot']]);
  assert.equal(sent('client:mocked_request').at(-1).ruleId, 'm1');
  const complete = sent('client:network:request_complete').at(-1);
  assert.equal(complete.responseHeaders['x-devconnect-mock'], 'm1');
  assert.equal(complete.responseBody, 'teapot');

  desktop('server:network:throttle', { offline: true });
  await assert.rejects(fetch('https://api.example.com/mocked'), /Network request failed/);
  desktop('server:network:throttle', { latencyMs: 60 });
  const start = Date.now();
  assert.equal(await (await fetch('https://api.example.com/mocked')).text(), 'teapot');
  assert.ok(Date.now() - start >= 55);
  desktop('server:network:throttle', {});
  desktop('server:mock_rules_update', { rules: [] });
});

test('with XHR capture on, the axios interceptor leaves its requests to it: no double report', () => {
  const { setupAxiosInterceptor } = require('../dist/interceptors/network/axiosInterceptor.js');
  let onRequest;
  setupAxiosInterceptor({ interceptors: { request: { use: (fn) => { onRequest = fn; } }, response: { use: () => {} } } });
  const starts = sent('client:network:request_start').length;
  const config = onRequest({ url: '/users', baseURL: 'https://api.example.com', method: 'get' });
  assert.equal(config._dcRequestId, undefined);
  assert.equal(sent('client:network:request_start').length, starts);
});
