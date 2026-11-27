import { AppState, NativeModules } from 'react-native';

// Captured before the app can install the WebSocket interceptor: DevConnect's own
// sockets must never be wrapped, or reporting a frame would send (and report) another.
export const NativeWebSocket: typeof WebSocket = (globalThis as any).WebSocket;

// ---- Encrypted host cache (persists via AsyncStorage if available) ----

const CACHE_KEY = 'DcN3t$ecR7!';
let _cachedHost: { host: string; machineId: string } | null = null;

function xorCipher(input: string, key: string): string {
  let out = '';
  for (let i = 0; i < input.length; i++) {
    out += String.fromCharCode(input.charCodeAt(i) ^ key.charCodeAt(i % key.length));
  }
  return out;
}

function encryptCache(data: object): string {
  const plain = JSON.stringify(data);
  // XOR then base64
  const xored = xorCipher(plain, CACHE_KEY);
  // Use btoa-safe encoding (char codes 0-255)
  try { return btoa(xored); } catch (_) {
    return (globalThis as any).Buffer.from(xored, 'binary').toString('base64');
  }
}

function decryptCache(encrypted: string): any {
  try {
    let decoded: string;
    try { decoded = atob(encrypted); } catch (_) {
      decoded = (globalThis as any).Buffer.from(encrypted, 'base64').toString('binary');
    }
    const plain = xorCipher(decoded, CACHE_KEY);
    return JSON.parse(plain);
  } catch (_) { return null; }
}

export async function saveHostCache(host: string, machineId?: string): Promise<void> {
  _cachedHost = machineId ? { host, machineId } : null;
  // If we have no machineId to associate the host with, write a minimal entry
  // (preserves in-memory reconnect for the lifetime of this process).
  try {
    const AsyncStorage = require('@react-native-async-storage/async-storage')?.default;
    if (AsyncStorage) {
      const payload: any = { h: host, t: Date.now() };
      if (machineId) payload.m = machineId;
      const encrypted = encryptCache(payload);
      await AsyncStorage.setItem('__dc_s', encrypted);
    }
  } catch (_) {}
}

async function clearHostCache(): Promise<void> {
  _cachedHost = null;
  try {
    const AsyncStorage = require('@react-native-async-storage/async-storage')?.default;
    if (AsyncStorage) {
      await AsyncStorage.removeItem('__dc_s');
    }
  } catch (_) {}
}

async function readHostCache(): Promise<{ host: string; machineId: string } | null> {
  if (_cachedHost) return _cachedHost;
  try {
    const AsyncStorage = require('@react-native-async-storage/async-storage')?.default;
    if (AsyncStorage) {
      const encrypted = await AsyncStorage.getItem('__dc_s');
      if (encrypted) {
        const data = decryptCache(encrypted);
        // Legacy caches (no machineId) cannot be verified and would re-trigger
        // the simulator/device-swap bug we are fixing — treat them as absent.
        if (data && typeof data.h === 'string' && typeof data.m === 'string' &&
            Date.now() - data.t < 24 * 60 * 60 * 1000) {
          _cachedHost = { host: data.h, machineId: data.m };
          return _cachedHost;
        }
      }
    }
  } catch (_) {}
  return null;
}

// ---- Auto-detect host (supports real device iOS/Android) ----

// Captured before DevConnect patches XHR, so discovery probes are never captured or mocked.
const NativeXHR: any = (globalThis as any).XMLHttpRequest;
const APP_NAME = 'DevConnect Manage Tool';
const BEACON_PORT = 41234;
/** Emulator/simulator/USB (adb reverse) addresses of the dev machine. */
const LOCAL_HOSTS = ['localhost', '10.0.2.2', '10.0.3.2', '127.0.0.1'];

type IsRejected = (host: string, machineId: string) => boolean;

/** The machineId of the DevConnect desktop answering `GET http://host:port/`; null for anything else (an open port isn't enough). */
function probe(host: string, port: number, timeoutMs: number): Promise<string | null> {
  return new Promise((resolve) => {
    let xhr: any = null;
    const timer = setTimeout(() => {
      try { xhr?.abort(); } catch (_) {}
      resolve(null);
    }, timeoutMs);
    const done = (machineId: string | null) => {
      clearTimeout(timer);
      resolve(machineId);
    };
    try {
      xhr = new NativeXHR();
      xhr.onload = () => {
        try {
          const info = JSON.parse(xhr.responseText);
          done(info?.app === APP_NAME ? String(info.machineId ?? '') : null);
        } catch (_) {
          done(null);
        }
      };
      xhr.onerror = xhr.ontimeout = () => done(null);
      xhr.open('GET', `http://${host}:${port}/`);
      xhr.timeout = timeoutMs;
      xhr.send();
    } catch (_) {
      done(null);
    }
  });
}

/** The first of [hosts] (probed at once) where a desktop answers. */
function firstFound(hosts: string[], port: number, timeoutMs: number, isRejected: IsRejected): Promise<string | null> {
  return new Promise((resolve) => {
    let left = hosts.length;
    if (left === 0) resolve(null);
    for (const host of hosts) {
      probe(host, port, timeoutMs).then((machineId) => {
        if (machineId !== null && !isRejected(host, machineId)) resolve(host);
        else if (--left === 0) resolve(null);
      });
    }
  });
}

/** A desktop in [subnet] (.1–.254), at most 32 probes at a time. */
async function scan(subnet: string, port: number, isRejected: IsRejected): Promise<string | null> {
  const hosts = Array.from({ length: 254 }, (_, i) => `${subnet}.${i + 1}`);
  let found: string | null = null;
  const worker = async () => {
    for (let host = hosts.shift(); host && !found; host = hosts.shift()) {
      const machineId = await probe(host, port, 300);
      if (machineId !== null && !isRejected(host, machineId)) found = host;
    }
  };
  await Promise.all(Array.from({ length: 32 }, worker));
  return found;
}

/** The /24 of this device's Wi-Fi or Ethernet address (from NetInfo when installed, else Metro's host). */
async function ownSubnet(devHost: string | null): Promise<string | null> {
  let ip: unknown = devHost;
  try {
    const state = await require('@react-native-community/netinfo').default.fetch();
    if (state?.type === 'wifi' || state?.type === 'ethernet') ip = state.details?.ipAddress ?? ip;
  } catch (_) {}
  return /^(\d{1,3}\.\d{1,3}\.\d{1,3})\.\d{1,3}$/.exec(String(ip ?? ''))?.[1] ?? null;
}

/**
 * The host of the desktop's UDP beacon (needs the optional react-native-udp):
 * one from [wanted], the machine connected to last, wins at once; otherwise
 * the first heard within [windowMs].
 */
function listenForBeacon(port: number, wanted: string | undefined, isRejected: IsRejected, windowMs = 2500): Promise<string | null> {
  let udp: any;
  try {
    udp = require('react-native-udp');
    udp = udp?.default ?? udp;
  } catch (_) {
    return Promise.resolve(null);
  }
  if (typeof udp?.createSocket !== 'function') return Promise.resolve(null);
  return new Promise((resolve) => {
    let first: string | null = null;
    let socket: any = null;
    const finish = (host: string | null) => {
      clearTimeout(timer);
      try { socket?.close(); } catch (_) {}
      socket = null;
      resolve(host);
    };
    const timer = setTimeout(() => finish(first), windowMs);
    try {
      socket = udp.createSocket({ type: 'udp4', reusePort: true });
      socket.on('message', (data: any, rinfo: any) => {
        try {
          const beacon = JSON.parse(String(data));
          const host = rinfo?.address;
          if (beacon?.type !== 'devconnect_beacon' || beacon.port !== port || typeof host !== 'string') return;
          if (isRejected(host, String(beacon.machineId ?? ''))) return;
          if (wanted && beacon.machineId === wanted) finish(host);
          else first ??= host;
        } catch (_) {}
      });
      socket.on('error', () => finish(first));
      socket.bind(BEACON_PORT);
    } catch (_) {
      finish(null);
    }
  });
}

/**
 * Extract the dev server host from Metro's scriptURL.
 * This is how Reactotron auto-discovers the desktop IP on real devices —
 * the RN runtime already knows the dev machine's IP because Metro serves
 * the JS bundle from it.
 */
function getDevServerHost(): string | null {
  try {
    // React Native exposes the bundle URL via SourceCode native module
    const scriptURL =
      NativeModules?.SourceCode?.scriptURL ??
      NativeModules?.SourceCode?.getConstants?.()?.scriptURL;
    if (scriptURL && typeof scriptURL === 'string') {
      // scriptURL looks like "http://192.168.1.5:8081/index.bundle?..."
      const match = scriptURL.match(/^https?:\/\/([^:\/]+)/);
      if (match && match[1] && match[1] !== 'localhost' && match[1] !== '127.0.0.1') {
        return match[1];
      }
    }
  } catch (_) {}
  return null;
}

/** The host of a DevConnect desktop to connect to, or null when none was found. */
export async function autoDetectHost(port: number, isRejected: IsRejected): Promise<string | null> {
  // 0. Cached host from a previous session, if the same desktop (machineId)
  //    still answers there — not some other device that took the IP (e.g.
  //    an iOS Simulator ↔ real iPhone swap on the same network).
  const cached = await readHostCache();
  if (cached) {
    const machineId = await probe(cached.host, port, 1500);
    if (machineId === cached.machineId && !isRejected(cached.host, machineId)) return cached.host;
    await clearHostCache();
  }

  // 1. Metro's host (a real device gets the dev machine's IP from the bundle
  //    URL) and the emulator/simulator/USB addresses, all at once.
  const devHost = getDevServerHost();
  const local = await firstFound(devHost ? [devHost, ...LOCAL_HOSTS] : LOCAL_HOSTS, port, 800, isRejected);
  if (local) return local;
  if (AppState?.currentState === 'background') return null;

  // 2. The desktop's UDP beacon, preferring the machine we connected to last.
  const heard = await listenForBeacon(port, cached?.machineId, isRejected);
  if (heard) return heard;

  // 3. This device's own /24.
  const subnet = await ownSubnet(devHost);
  return subnet ? scan(subnet, port, isRejected) : null;
}
