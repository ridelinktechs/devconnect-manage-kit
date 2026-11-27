import type { DevConnect } from '../client';
import { asMetadata, errorReplacer, safeString } from './util';

  // ---- Console interceptor ----

export function patchConsole(dc: DevConnect): void {
  const orig = {
    log: console.log.bind(console), warn: console.warn.bind(console),
    error: console.error.bind(console), debug: console.debug.bind(console),
    info: console.info.bind(console), trace: console.trace?.bind(console),
  };
  dc.originalConsole = orig;

  const systemPrefixes = [
    'Running "', 'BUNDLE ', 'nativeRequire ', 'Require cycle:', 'Remote debugger',
    'Debugger and device', 'Download the React DevTools', 'New NativeEventEmitter',
    'Sending `', 'ViewManager:', 'Unbalanced calls', 'componentWillReceiveProps',
    'componentWillMount', 'Each child in a list', 'VirtualizedList:', 'LogBox',
    '[DevConnect]',
  ];

  // `{}` alone is noise; an Error, a Date or a Map has no own keys either but is not.
  const isEmptyObj = (args: any[]) => {
    if (args.length === 1 && typeof args[0] === 'object' && args[0] !== null) {
      try {
        const proto = Object.getPrototypeOf(args[0]);
        if ((proto === Object.prototype || proto === null) && Object.keys(args[0]).length === 0) return true;
      } catch (_) {}
    }
    return false;
  };

  const isSys = (args: any[]) => args.length === 0 || isEmptyObj(args) || systemPrefixes.some((p) => safeString(args[0]).startsWith(p));
  const toStr = (args: any[]) => args.map((a) => {
    if (typeof a === 'string') return a;
    if (a instanceof Error) return `${a.name}: ${a.message}`;
    try { return JSON.stringify(a, errorReplacer, 2); } catch (_) { return safeString(a); }
  }).join(' ');

  const patch = (method: string, level: string, origFn: Function) => (...args: any[]) => {
    origFn(...args);
    try {
      if (isSys(args)) return;
      const metadata = args.length === 1 ? asMetadata(args[0]) : undefined;
      const stack = args.find((a) => a instanceof Error)?.stack;
      dc.send('client:log', {
        level, message: toStr(args), tag: `console.${method}`,
        ...(metadata ? { metadata } : {}),
        ...(stack ? { stackTrace: String(stack) } : {}),
      });
    } catch (_) {}
  };

  console.log = patch('log', 'debug', orig.log);
  console.debug = patch('debug', 'debug', orig.debug);
  console.info = patch('info', 'info', orig.info);
  console.warn = patch('warn', 'warn', orig.warn);
  console.error = patch('error', 'error', orig.error);
  if (console.trace) console.trace = patch('trace', 'debug', orig.trace!);
}
