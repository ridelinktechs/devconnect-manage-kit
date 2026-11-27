import { Platform, NativeModules, Dimensions, Linking } from 'react-native';
import type { DevConnect } from '../client';
import { resumeBreakpoint, setBreakpoints } from '../network/breakpoints';
import { replayRequest } from '../network/replay';
import { captureComponentTree, withTimeout, type LayoutNode } from '../plugins/layout/layoutInspector';
import { SDK_VERSION } from '../version';
import type { Session } from './connection';
import { MAX_QUERY_ROWS, sqliteTables, type StorageAdapter } from './databases';
import { generateId } from './util';

/** Protocol features this SDK implements, announced in the handshake. */
const CAPABILITIES = ['heartbeat', 'pairing', 'correlation', 'ack', 'breakpoints', 'chunk'];

/**
 * Runs a desktop command. A session that isn't trusted refuses it
 * (`not_paired`) and returns false. Commands with a result message of
 * their own reply with it; the others with `client:command_ack` or
 * `client:command_rejected`. Every reply carries the command's
 * correlationId (its id when the desktop set none).
 */
export function handleServerCommand(dc: DevConnect, msg: Record<string, any>, p: Record<string, any>): boolean {
  const type: string = msg.type;
  const cid: string | undefined = msg.correlationId ?? msg.id;
  const done = (reason?: string) =>
    dc.send(reason ? 'client:command_rejected' : 'client:command_ack', reason ? { command: type, reason } : { command: type }, cid);
  if (!dc._session?.trusted) {
    done('not_paired');
    return false;
  }
  switch (type) {
    case 'server:redux:dispatch':
      if (!dc._reduxStore || !p.action) done('no_handler');
      else done(_runAppHandler(dc, 'Redux dispatch', () => dc._reduxStore.dispatch(p.action)));
      break;
    case 'server:state:restore':
      if (!dc._stateRestoreHandler) done('no_handler');
      else if (p.state == null) done('error: no state');
      else done(_runAppHandler(dc, 'onStateRestore', () => dc._stateRestoreHandler!(p.state)));
      break;
    case 'server:custom:command': {
      const command = p.command;
      const handler = dc._customCommandHandlers.get(command);
      if (!handler) {
        done('no_handler');
        break;
      }
      // Async handlers resolve before the result goes back; a throw
      // (sync or async) is reported as the error.
      Promise.resolve()
        .then(() => handler(p.args))
        .then(
          (result) => dc.send('client:custom:command_result', { command, result }, cid),
          (e: any) => dc.send('client:custom:command_result', { command, error: e?.message ?? String(e) }, cid),
        );
      break;
    }
    case 'server:storage:request_all':
    case 'server:storage:write':
    case 'server:storage:delete':
    case 'server:storage:clear':
      // The storage's contents answer request_all; the edits also get an ack.
      _handleStorageCommand(dc, type, p, cid).then((reason) => {
        if (reason || type !== 'server:storage:request_all') done(reason);
      });
      break;
    case 'server:layout:capture':
      _layoutSnapshot(dc).then(
        (snapshot) => dc.send('client:layout:snapshot', snapshot, cid),
        (e: any) => dc.send('client:layout:snapshot', { error: String(e?.message ?? e) }, cid),
      );
      break;
    case 'server:database:request_schema':
      _databaseSchemas(dc).then((databases) => dc.send('client:database:schema', { databases }, cid));
      break;
    case 'server:database:query':
      _runDatabaseQuery(dc, p.database, p.sql ?? '').then((result) => dc.send('client:database:query_result', result, cid));
      break;
    case 'server:open_url':
      // Deep link: the app's own Linking handlers route it.
      if (typeof p.url !== 'string') done('error: no url');
      else Linking.openURL(p.url).then(() => done(), (e: any) => done(`error: ${e?.message ?? e}`));
      break;
    case 'server:dev_menu':
      if (typeof NativeModules.DevMenu?.show !== 'function') {
        done('unsupported');
      } else {
        NativeModules.DevMenu.show();
        done();
      }
      break;
    case 'server:network:throttle':
      dc._throttle = { latencyMs: Math.max(0, Number(p.latencyMs) || 0), offline: p.offline === true };
      done();
      break;
    case 'server:network:replay':
      done(replayRequest(p));
      break;
    case 'server:mock_rules_update':
      // Always the full rule list (empty clears). Lazy require: that module imports the client.
      if (!Array.isArray(p.rules)) done('error: rules is not a list');
      else {
        require('../interceptors/network/mockServerInterceptor').setMockRules(p.rules);
        done();
      }
      break;
    case 'server:breakpoints:update':
      done(setBreakpoints(p.rules) ? undefined : 'error: rules is not a list');
      break;
    case 'server:breakpoint:resume':
      done(resumeBreakpoint(p) ? undefined : 'error: no request waits for this hit');
      break;
    case 'server:reload':
    case 'server:hot_restart':
      // RN has no lighter restart than a reload: both reload the bundle.
      if (!dc._reloadHandler && typeof (NativeModules as any).DevSettings?.reload !== 'function') {
        done('unsupported');
      } else {
        done(); // before the reload tears the JS context down
        _reloadApp(dc);
      }
      break;
  }
  return true;
}

/** Runs code the app supplied; a throw shows in the desktop's Console and is the command's rejection. */
function _runAppHandler(dc: DevConnect, name: string, run: () => void): string | undefined {
  try {
    run();
    return undefined;
  } catch (e: any) {
    dc.send('client:log', {
      level: 'error',
      message: `${name} threw: ${e?.message ?? String(e)}`,
      tag: 'DevConnect',
      ...(e?.stack ? { stackTrace: String(e.stack) } : {}),
    });
    return `error: ${e?.message ?? String(e)}`;
  }
}

/**
 * Default handler for `server:reload`.
 *
 * RN offers a public `DevSettings.reload()` (auto-linked from
 * `react-native`) that's the same path the dev menu's "Reload" option
 * uses — it tears down the bridge and re-bootstraps the JS bundle from
 * Metro. Works in dev builds only; release builds no-op.
 *
 * Apps can register a custom reload handler via
 * `DevConnect.registerReloadHandler(() => { ... })` to wipe in-memory
 * caches before the reload (e.g. Redux/MobX stores).
 */
export function _reloadApp(dc: DevConnect): void {
  // Try the custom handler first. If it succeeds we're done — the
  // handler takes full responsibility for the reload. If it throws,
  // we DO fall through to the default DevSettings.reload() below,
  // so the user still gets a reload even when their custom code
  // crashed mid-execution.
  if (dc._reloadHandler) {
    try {
      dc._reloadHandler();
      return;
    } catch (_) {
      // handler threw — continue to default below
    }
  }
  try {
    const DevSettings = (NativeModules as any).DevSettings;
    if (DevSettings && typeof DevSettings.reload === 'function') {
      // DevSettings.reload() takes no arguments. Older versions of the
      // native side may still throw "called with 1 arguments but expects
      // 0" if you pass anything — keep the call empty to stay compatible.
      DevSettings.reload();
    }
  } catch (_) {
    // DevSettings not available (release build / not yet initialized)
  }
}

/** Sends `client:handshake` right away (the queue waits for the handshake) and announces the custom commands. */
export function sendHandshake(dc: DevConnect, session: Session): void {
  const os = Platform.OS; // 'ios' | 'android'
  const version = Platform.Version; // e.g. '17.4' (iOS) or 34 (Android API level)
  const osLabel = os === 'ios' ? 'iOS' : os === 'android' ? 'Android' : os;

  // Get actual device model name
  let deviceModel = `${osLabel} Device`;
  try {
    if (os === 'ios') {
      // iOS: prefer interfaceIdiom (iPhone/iPad/tv) over generic systemName
      const constants = (NativeModules.PlatformConstants || NativeModules.DeviceInfo) as Record<string, any> | undefined;
      const iosModel = constants?.interfaceIdiom;
      const systemName = constants?.systemName;
      if (iosModel === 'phone') {
        deviceModel = 'iPhone';
      } else if (iosModel === 'pad') {
        deviceModel = 'iPad';
      } else if (iosModel === 'tv') {
        deviceModel = 'tvOS Device';
      } else if (systemName) {
        deviceModel = `${systemName} Device`;
      }
    } else if (os === 'android') {
      // Android: get model from PlatformConstants
      const constants = (NativeModules.PlatformConstants || Platform.constants) as Record<string, any> | undefined;
      const model = constants?.Model || constants?.Brand;
      if (model) {
        deviceModel = model;
      }
    }
  } catch (_) {
    // Fallback to generic name
  }
  // react-native-device-info, when installed, knows the real name (a simulator's is its
  // model); without it the install id's start tells same-model devices apart.
  let deviceName = `${deviceModel} (${dc.deviceId.slice(0, 4)})`;
  try {
    const name = require('react-native-device-info').getDeviceNameSync();
    if (typeof name === 'string' && name && name !== 'unknown') deviceName = name;
  } catch (_) {}

  const payload = {
    deviceInfo: {
      deviceId: dc.deviceId,
      deviceName,
      platform: 'react_native',
      osVersion: `${osLabel} ${version}`,
      appName: dc.config.appName,
      appVersion: dc.config.appVersion,
      ...(dc.config.versionCode ? { versionCode: dc.config.versionCode } : {}),
      sdkVersion: SDK_VERSION,
    },
    nonce: session.nonce,
    capabilities: CAPABILITIES,
    trust: session.trust,
  };
  try {
    dc.ws?.send(JSON.stringify({ id: generateId(), type: 'client:handshake', deviceId: dc.deviceId, timestamp: Date.now(), payload }));
  } catch (_) {}
  _announceCommands(dc);
}

/** Read / write / delete / clear a registered storage, then send its contents; the rejection reason when it can't. */
export async function _handleStorageCommand(
  dc: DevConnect,
  type: string,
  p: Record<string, any>,
  correlationId?: string,
): Promise<string | undefined> {
  const targets: Array<[string, StorageAdapter | undefined]> = p.storageType
    ? [[p.storageType, dc._storages.get(p.storageType)]]
    : [...dc._storages];
  let reason: string | undefined = 'no_handler';
  for (const [storageType, adapter] of targets) {
    if (!adapter) continue;
    try {
      if (type === 'server:storage:write') await adapter.set(p.key, p.value);
      else if (type === 'server:storage:delete') await adapter.remove(p.key);
      else if (type === 'server:storage:clear') await adapter.clear();
      dc.send('client:storage:all_data', { storageType, entries: await adapter.getAll() }, correlationId);
      if (reason === 'no_handler') reason = undefined;
    } catch (e: any) {
      reason = `error: ${e?.message ?? String(e)}`;
      dc.send('client:storage:all_data', { storageType, entries: {}, error: e?.message ?? String(e) }, correlationId);
    }
  }
  return reason;
}

/** Screen size, the registered screenshot and the component tree, for the Layout tab. */
export async function _layoutSnapshot(dc: DevConnect): Promise<Record<string, any>> {
  const { width, height } = Dimensions.get('window');
  // A failure is reported, not swallowed: an empty tree alone says nothing.
  let roots: LayoutNode[] = [];
  let truncated = false;
  let error: string | undefined;
  try {
    ({ roots, truncated } = await captureComponentTree());
  } catch (e: any) {
    error = String(e?.message ?? e);
  }
  let screenshot: string | null = null;
  if (dc._screenshot) {
    try {
      screenshot = String(await withTimeout(dc._screenshot(), 5000))
        .replace(/^data:image\/\w+;base64,/, '');
    } catch (_) {
      // The tree is still useful without a picture.
    }
  }
  return {
    width,
    height,
    screenshot,
    root: roots.length === 1
      ? roots[0]
      : { id: 'root', name: 'Root', x: 0, y: 0, w: width, h: height, props: {}, children: roots },
    ...(truncated ? { truncated } : {}),
    ...(error ? { error } : {}),
  };
}

export async function _databaseSchemas(dc: DevConnect): Promise<Array<Record<string, any>>> {
  const schemas: Array<Record<string, any>> = [];
  for (const [name, query] of dc._databases) {
    schemas.push({ name, tables: await sqliteTables(query) });
  }
  return schemas;
}

export async function _runDatabaseQuery(dc: DevConnect, database: string | undefined, sql: string): Promise<Record<string, any>> {
  const start = Date.now();
  const result: Record<string, any> = { database };
  try {
    const query = dc._databases.get(database ?? '') ?? dc._databases.values().next().value;
    if (!query) throw new Error('No database registered with DevConnect.registerDatabase');
    const limited = /^\s*(select|with)\b/i.test(sql)
      ? `SELECT * FROM (${sql.replace(/[\s;]+$/, '')}\n) LIMIT ${MAX_QUERY_ROWS + 1}`
      : sql;
    let rows: Array<Record<string, any>>;
    try {
      rows = (await query(limited)) ?? [];
    } catch (e) {
      if (limited === sql) throw e;
      rows = (await query(sql)) ?? [];
    }
    result.columns = rows.length > 0 ? Object.keys(rows[0]) : [];
    result.rows = rows.slice(0, MAX_QUERY_ROWS);
    result.truncated = rows.length > MAX_QUERY_ROWS;
  } catch (e: any) {
    result.columns = [];
    result.rows = [];
    result.error = e?.message ?? String(e);
  }
  result.executionTimeMs = Date.now() - start;
  return result;
}

/** Tells the desktop which custom commands it can run (Commands panel). */
export function _announceCommands(dc: DevConnect): void {
  dc.send('client:custom:commands', {
    commands: [...dc._customCommandHandlers.keys()],
  });
}
