import type { DevConnect } from '../client';
import { releaseBreakpoints } from '../network/breakpoints';
import { hmacSha256Hex, randomHex, safeEqual } from './hash';
import { NativeWebSocket, autoDetectHost, saveHostCache } from './hostDiscovery';
import { handleServerCommand, sendHandshake } from './serverCommands';
import { generateId } from './util';

/**
 * Messages longer than this go out in chunks of this many characters, one
 * at a time, to desktops that ack them: OkHttp (RN's WebSocket on Android)
 * drops the connection once 16 MB wait to be sent.
 */
const CHUNK_SIZE = 256 * 1024;

/** A chunk the desktop hasn't acked after this long gives up the rest of its message. */
const CHUNK_ACK_TIMEOUT = 15_000;

/** The offline queue keeps the newest messages within both bounds. */
const MAX_QUEUE = 1000;
const MAX_QUEUE_BYTES = 5 * 1024 * 1024;

/** Auto mode runs a full discovery at most this often; in between it retries the last host. */
const DISCOVERY_INTERVAL = 60_000;

/** Hosts that reach the machine running the app (adb reverse included). */
const LOOPBACK = ['localhost', '127.0.0.1', '::1', '[::1]', '10.0.2.2', '10.0.3.2'];

/** Credential headers masked in network events sent to a desktop that isn't paired. */
const SECRET_HEADERS = /^(authorization|proxy-authorization|cookie|set-cookie|x-api-key|x-auth-token)$/i;

/** What one socket's handshake established. */
export interface Session {
  nonce: string;
  trust: 'loopback' | 'pairing' | 'none';
  /** Loopback, or a pairing proof that checked out: commands run and nothing is masked. */
  trusted: boolean;
  /** Set by `server:hello` (empty from desktops that send none). */
  machineId?: string;
  /** The desktop acks `client:chunk` pieces. */
  chunks: boolean;
  /** The device id the desktop gave this socket (`<id>-2` when another device has ours). */
  deviceId?: string;
  lastInbound: number;
}

/** Desktops (host + machineId) that failed the pairing check: skipped for the rest of the process. */
const rejected = new Set<string>();
const isRejected = (host: string, machineId: string): boolean => rejected.has(`${host}|${machineId}`);
let lastDiscovery = 0;

/** Connects to the configured host or, in auto mode, to the one discovery finds. */
export function start(dc: DevConnect): void {
  if (!dc.config.auto) return connect(dc);
  lastDiscovery = Date.now();
  autoDetectHost(dc.config.port, isRejected).then(
    (host) => {
      if (host) dc.config.host = host;
      connect(dc);
    },
    () => connect(dc),
  );
}

export function connect(dc: DevConnect): void {
  closeSocket(dc);
  if (dc._stopped || !dc.config.enabled) return;
  const host = dc.config.host;
  const trust = LOOPBACK.includes(host) ? 'loopback' : dc.config.pairingCode ? 'pairing' : 'none';
  const session: Session = { nonce: randomHex(16), trust, trusted: trust === 'loopback', chunks: false, lastInbound: Date.now() };
  dc._session = session;
  let ws: WebSocket;
  try {
    ws = new NativeWebSocket(`ws://${host}:${dc.config.port}`);
  } catch (_) {
    scheduleReconnect(dc);
    return;
  }
  dc.ws = ws;
  ws.onmessage = (event: WebSocketMessageEvent) => {
    if (dc.ws === ws) receive(dc, session, event);
  };
  ws.onclose = ws.onerror = () => {
    if (dc.ws === ws) drop(dc);
  };
}

/** disconnect(): closes the socket and never reconnects. */
export function stop(dc: DevConnect): void {
  dc._stopped = true;
  if (dc.reconnectTimer) clearTimeout(dc.reconnectTimer);
  dc.reconnectTimer = null;
  closeSocket(dc);
  releaseBreakpoints();
}

function closeSocket(dc: DevConnect): void {
  const ws = dc.ws;
  dc.ws = null;
  dc.connected = false;
  if (dc._heartbeat) clearInterval(dc._heartbeat);
  dc._heartbeat = null;
  _stopChunks(dc);
  if (!ws) return;
  ws.onopen = ws.onmessage = ws.onclose = ws.onerror = null;
  try { ws.close(); } catch (_) {}
}

/** The connection is gone or dead: held requests go on, and a new attempt is scheduled. */
function drop(dc: DevConnect): void {
  closeSocket(dc);
  releaseBreakpoints();
  scheduleReconnect(dc);
}

function scheduleReconnect(dc: DevConnect): void {
  if (!dc.config.enabled || dc._stopped) return;
  if (dc.reconnectTimer) clearTimeout(dc.reconnectTimer);
  // 1 s, 2 s, 4 s… up to 30 s, ±20 %.
  const delay = Math.min(30_000, 1000 * 2 ** Math.min(dc._retries++, 5)) * (0.8 + Math.random() * 0.4);
  dc.reconnectTimer = setTimeout(() => {
    dc.reconnectTimer = null;
    if (dc.config.auto && Date.now() - lastDiscovery >= DISCOVERY_INTERVAL) start(dc);
    else connect(dc);
  }, delay);
}

function receive(dc: DevConnect, session: Session, event: WebSocketMessageEvent): void {
  let msg: any;
  try {
    msg = JSON.parse(event.data as string);
  } catch (_) {
    return;
  }
  if (!msg || typeof msg !== 'object' || typeof msg.type !== 'string') return;
  session.lastInbound = Date.now();
  const p = msg.payload && typeof msg.payload === 'object' ? msg.payload : {};
  if (msg.type === 'server:hello') hello(dc, session, p);
  else if (msg.type === 'server:handshake_ack') handshakeAck(dc, session, p);
  else if (msg.type === 'server:ping') {
    if (dc.connected) dc.send('client:pong', { t: p.t });
  } else if (msg.type === 'server:chunk_ack') {
    if (p.id === dc._bigId) _chunkAcked(dc);
  } else if (msg.type.startsWith('server:') && !handleServerCommand(dc, msg, p)) {
    return; // refused: nothing else runs
  }

  // Dispatch to any internal plugin subscribers. Handlers are
  // invoked in registration order; errors are swallowed so one
  // bad plugin can't break the receive loop.
  for (const handler of dc._serverMessageHandlers) {
    try { handler(msg); } catch (e) { /* eslint-disable-next-line no-console */ console.warn('[DevConnect] handler err', e); }
  }
}

function hello(dc: DevConnect, session: Session, p: Record<string, any>): void {
  if (session.machineId !== undefined) return;
  session.machineId = typeof p.machineId === 'string' ? p.machineId : '';
  const capabilities: unknown[] = Array.isArray(p.capabilities) ? p.capabilities : [];
  // Desktops before 1.1 never ack a chunk: they get every message whole.
  const [major, minor] = String(p.version ?? '').split('.').map(Number);
  session.chunks = capabilities.includes('chunk') || major > 1 || (major === 1 && minor >= 1);
  startHeartbeat(dc, session, p.heartbeatMs);
  if (isRejected(dc.config.host, session.machineId)) {
    lastDiscovery = 0;
    return drop(dc);
  }
  sendHandshake(dc, session);
  if (!dc.config.pairingCode) ready(dc, session);
}

function handshakeAck(dc: DevConnect, session: Session, p: Record<string, any>): void {
  if (typeof p.deviceId === 'string') session.deviceId = p.deviceId;
  startHeartbeat(dc, session, p.heartbeatMs);
  const code = dc.config.pairingCode;
  if (!code || dc.connected || session.machineId === undefined) return;
  const proof = typeof p.pairingProof === 'string' ? p.pairingProof : '';
  if (safeEqual(proof, hmacSha256Hex(code, `${session.nonce}:${session.machineId}`))) {
    session.trusted = true;
    return ready(dc, session);
  }
  rejected.add(`${dc.config.host}|${session.machineId}`);
  // Locally only: nothing goes to a desktop that failed the check.
  (dc.originalConsole?.warn ?? console.warn)(`DevConnect: ${dc.config.host} failed the pairing check`);
  lastDiscovery = 0; // auto mode: look for another desktop right away
  drop(dc);
}

/** A desktop that pings: silence for 3 pings means the connection is dead. */
function startHeartbeat(dc: DevConnect, session: Session, heartbeatMs: unknown): void {
  if (typeof heartbeatMs !== 'number' || !(heartbeatMs > 0)) return;
  if (dc._heartbeat) clearInterval(dc._heartbeat);
  // The value comes from the socket: checking more than once a second would only burn the JS thread.
  dc._heartbeat = setInterval(() => {
    if (Date.now() - session.lastInbound > 3 * heartbeatMs) drop(dc);
  }, Math.max(heartbeatMs, 1000));
}

/** The handshake is through: what waited in the queue goes out. */
function ready(dc: DevConnect, session: Session): void {
  dc.connected = true;
  dc._retries = 0;
  if (session.machineId) saveHostCache(dc.config.host, session.machineId).catch(() => {});
  const queue = dc.messageQueue;
  dc.messageQueue = [];
  dc._queueBytes = 0;
  for (const json of queue) _wsSend(dc, json);
  _sendChunk(dc);
}

/** Keeps [json] for the next connection, dropping the oldest past MAX_QUEUE messages or MAX_QUEUE_BYTES. */
export function enqueue(dc: DevConnect, json: string): void {
  dc.messageQueue.push(json);
  dc._queueBytes += json.length;
  while (dc.messageQueue.length > MAX_QUEUE || dc._queueBytes > MAX_QUEUE_BYTES) {
    dc._queueBytes -= dc.messageQueue.shift()!.length;
  }
}

/** Sends [json] now, or in chunks by [_sendChunk] when it's longer than CHUNK_SIZE. */
export function _wsSend(dc: DevConnect, json: string): void {
  if (!dc._session?.trusted && json.includes('"type":"client:network:')) json = redact(json);
  if (json.length <= CHUNK_SIZE || !dc._session?.chunks) {
    try { dc.ws?.send(json); } catch (_) {}
    return;
  }
  dc._bigMessages.push(json);
  // Bounded like the queue; the message being sent stays.
  let bytes = dc._bigMessages.reduce((n, m) => n + m.length, 0);
  while (bytes > MAX_QUEUE_BYTES && dc._bigMessages.length > 1) bytes -= dc._bigMessages.splice(1, 1)[0].length;
  _sendChunk(dc);
}

/** A network event with its credential headers masked. */
function redact(json: string): string {
  try {
    const msg = JSON.parse(json);
    if (!String(msg.type).startsWith('client:network:')) return json;
    for (const key of ['requestHeaders', 'responseHeaders']) {
      const headers = msg.payload?.[key];
      if (!headers || typeof headers !== 'object') continue;
      for (const name of Object.keys(headers)) if (SECRET_HEADERS.test(name)) headers[name] = '[REDACTED]';
    }
    return JSON.stringify(msg);
  } catch (_) {
    return json;
  }
}

/** Sends the next chunk of the first big message, unless one still waits for its ack. */
function _sendChunk(dc: DevConnect): void {
  const json = dc._bigMessages[0];
  if (json === undefined || dc._chunkTimer || !dc.connected || !dc.ws) return;
  if (dc._bigSent === 0) dc._bigId = generateId();
  let end = Math.min(dc._bigSent + CHUNK_SIZE, json.length);
  const code = json.charCodeAt(end - 1);
  // A surrogate pair stays in one chunk.
  if (end < json.length && code >= 0xd800 && code < 0xdc00) end--;
  const data = json.slice(dc._bigSent, end);
  dc._bigSent = end;
  dc._chunkTimer = setTimeout(() => _chunkAcked(dc, true), CHUNK_ACK_TIMEOUT);
  dc.ws.send(JSON.stringify({ type: 'client:chunk', payload: { id: dc._bigId, data, last: end === json.length } }));
}

/** The chunk in flight was acked, or [timedOut], which gives up its message: on to the next one. */
function _chunkAcked(dc: DevConnect, timedOut = false): void {
  if (dc._chunkTimer) clearTimeout(dc._chunkTimer);
  dc._chunkTimer = null;
  if (timedOut || dc._bigSent >= (dc._bigMessages[0]?.length ?? 0)) {
    dc._bigMessages.shift();
    dc._bigSent = 0;
  }
  _sendChunk(dc);
}

/** The socket is gone, and the desktop's half of a big message with it: it goes again whole. */
function _stopChunks(dc: DevConnect): void {
  if (dc._chunkTimer) clearTimeout(dc._chunkTimer);
  dc._chunkTimer = null;
  dc._bigSent = 0;
}
