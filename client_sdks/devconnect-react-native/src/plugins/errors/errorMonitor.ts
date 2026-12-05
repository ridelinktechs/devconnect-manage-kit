/**
 * DevConnect Error Monitor Plugin
 *
 * Captures and reports errors from:
 * - JavaScript errors (unhandled exceptions, promise rejections)
 * - Native crashes (iOS/Android)
 */

import { NativeModules, Platform } from 'react-native';
import { DevConnect, safeString } from '../../client';

function getPlatformTag(): 'android' | 'ios' | 'js' {
  return Platform.OS as 'android' | 'ios';
}

interface ErrorReport {
  platform: 'android' | 'ios' | 'js';
  severity: 'error' | 'fatal' | 'crash' | 'warning' | 'info';
  message: string;
  stackTrace?: string;
  source?: string;
  metadata?: Record<string, any>;
}

function sendError(opts: ErrorReport): void {
  DevConnect.safeSend('client:error', {
    platform: opts.platform,
    severity: opts.severity,
    message: opts.message,
    ...(opts.stackTrace ? { stackTrace: opts.stackTrace } : {}),
    ...(opts.source ? { source: opts.source } : {}),
    ...(opts.metadata ? { metadata: opts.metadata } : {}),
    deviceInfo: getDeviceInfo(),
  });
}

function getDeviceInfo(): string {
  try {
    const os = Platform.OS;
    const version = Platform.Version;
    const constants = (NativeModules.PlatformConstants || Platform.constants) as Record<string, any> | undefined;
    let info = `${os} ${version}`;
    if (os === 'android' && constants) {
      info += ` | ${constants.Model || ''} ${constants.Product || ''}`;
    } else if (os === 'ios' && constants) {
      info += ` | ${constants.systemName || ''} ${constants.osVersion || ''}`;
    }
    return info;
  } catch (_) {
    return `${Platform.OS} ${Platform.Version}`;
  }
}

// ---- JS Error Handler (ErrorUtils + unhandledrejection) ----

/** True while something already reported (a native-crash line, a rejection) is passed on, so the JS reporter beneath doesn't report it again. */
let forwardingNativeCrash = false;

export function startJSErrorMonitor(): void {
  // Capture console.error that isn't our own to catch JS errors
  const originalError = console.error.bind(console);

  console.error = function(...args: any[]) {
    originalError(...args);

    try {
      if (forwardingNativeCrash) return;
      // Skip internal DevConnect errors
      const msg = safeString(args[0] ?? '');
      if (msg.startsWith('[DevConnect]') || msg.includes('[DC_')) return;

      // Parse error from console.error arguments
      const errorMsg = args.map((a) => {
        if (a instanceof Error) return a.message;
        if (typeof a === 'string') return a;
        try { return JSON.stringify(a); } catch (_) { return safeString(a); }
      }).join(' ');

      const stackTrace = args.find((a) => a instanceof Error)?.stack;

      sendError({
        platform: 'js',
        severity: 'error',
        message: errorMsg,
        stackTrace,
        source: 'console.error',
      });
    } catch (_) {}
  };

  trackRejections();

  // Global error handler for React Native
  // ErrorUtils is React Native's global error handler
  try {
    const ErrorUtils = (globalThis as any).ErrorUtils;
    if (ErrorUtils && typeof ErrorUtils.setGlobalHandler === 'function') {
      const originalHandler = ErrorUtils.getGlobalHandler?.() || ErrorUtils._globalHandler;
      ErrorUtils.setGlobalHandler((error: any, isFatal: boolean) => {
        const message = error?.message ?? String(error);
        const stackTrace = error?.stack;

        sendError({
          platform: 'js',
          severity: isFatal ? 'fatal' : 'error',
          message,
          stackTrace,
          source: 'ErrorUtils',
          metadata: { isFatal },
        });

        // Call original handler
        if (originalHandler) {
          try { originalHandler(error, isFatal); } catch (_) {}
        }
      });
    }
  } catch (_) {}
}

/**
 * Reports unhandled promise rejections through the tracker RN itself
 * installs in dev (RN has no window 'unhandledrejection'), still handing
 * each to RN's own handler (LogBox) — whose console.error isn't reported again.
 */
function trackRejections(): void {
  let rnOptions: any;
  try {
    rnOptions = require('react-native/Libraries/promiseRejectionTrackingOptions').default;
  } catch (_) {
    return; // older RN: its console.error for the rejection is reported instead
  }
  if (typeof rnOptions?.onUnhandled !== 'function') return;
  const options = {
    ...rnOptions,
    onUnhandled: (id: number, rejection: unknown) => {
      let message: string;
      if (rejection instanceof Error) message = `${rejection.name}: ${rejection.message}`;
      else {
        try { message = typeof rejection === 'string' ? rejection : JSON.stringify(rejection) ?? String(rejection); } catch (_) { message = safeString(rejection); }
      }
      sendError({
        platform: 'js',
        severity: 'error',
        message: `Unhandled promise rejection: ${message}`,
        stackTrace: rejection instanceof Error ? rejection.stack : undefined,
        source: 'unhandledrejection',
        metadata: { type: 'unhandled_promise_rejection' },
      });
      const forwarding = forwardingNativeCrash;
      forwardingNativeCrash = true;
      try { rnOptions.onUnhandled(id, rejection); } finally { forwardingNativeCrash = forwarding; }
    },
  };
  try {
    const hermes = (globalThis as any).HermesInternal;
    if (hermes?.hasPromise?.() && typeof hermes.enablePromiseRejectionTracker === 'function') {
      hermes.enablePromiseRejectionTracker(options);
    } else {
      require('promise/setimmediate/rejection-tracking').enable(options);
    }
  } catch (_) {}
}

// ---- Native Error Handler ----

interface NativeErrorModule {
  setJSExceptionHandler: (handler: (error: string, isFatal: boolean) => void, forceAppQuit: boolean) => void;
  setNativeExceptionHandler: (handler: (exceptionString: string) => void) => void;
}

// Start error monitoring for React Native
export function startErrorMonitor(): void {
  startJSErrorMonitor();

  const os = Platform.OS;

  // Capture JS errors via native module if available
  try {
    const RNErrorHandler = NativeModules.RNErrorHandler as NativeErrorModule | undefined;
    if (RNErrorHandler?.setJSExceptionHandler) {
      RNErrorHandler.setJSExceptionHandler((errorMessage: string, isFatal: boolean) => {
        sendError({
          platform: os as 'android' | 'ios',
          severity: isFatal ? 'fatal' : 'error',
          message: errorMessage,
          source: 'native.js_exception',
        });
      }, false);
    }
  } catch (_) {}

  // Capture native crashes
  try {
    const RNErrorHandler = NativeModules.RNErrorHandler as NativeErrorModule | undefined;
    if (RNErrorHandler?.setNativeExceptionHandler) {
      RNErrorHandler.setNativeExceptionHandler((exceptionString: string) => {
        sendError({
          platform: os as 'android' | 'ios',
          severity: 'crash',
          message: `Native crash: ${exceptionString.split('\n')[0]}`,
          stackTrace: exceptionString,
          source: 'native.crash',
          metadata: { originalException: exceptionString },
        });
      });
    }
  } catch (_) {}

  // Android-specific: catch Java exceptions via console.error patterns
  // iOS-specific: catch NSException patterns
  if (os === 'android') {
    // Intercept common Android crash patterns
    const originalConsoleError = console.error.bind(console);
    console.error = function(...args: any[]) {
      const msg = safeString(args[0] ?? '');
      const forwarding = forwardingNativeCrash;
      // Detect Android native errors
      if (msg.includes('java.lang.') || msg.includes('android.runtime') ||
          msg.includes('Native崩溃') || msg.includes('FATAL EXCEPTION')) {
        sendError({
          platform: 'android',
          severity: 'crash',
          message: msg.split('\n')[0],
          stackTrace: args.map(safeString).join('\n'),
          source: 'android.native',
        });
        forwardingNativeCrash = true;
      }
      try { originalConsoleError(...args); } finally { forwardingNativeCrash = forwarding; }
    };
  } else if (os === 'ios') {
    // Intercept iOS crash patterns
    const originalConsoleError = console.error.bind(console);
    console.error = function(...args: any[]) {
      const msg = safeString(args[0] ?? '');
      const forwarding = forwardingNativeCrash;
      // Detect iOS native errors
      if (msg.includes('*** NSException ***') || msg.includes('__NSCRASH') ||
          msg.includes('Thread <') && msg.includes('crashed')) {
        sendError({
          platform: 'ios',
          severity: 'crash',
          message: msg.split('\n')[0],
          stackTrace: args.map(safeString).join('\n'),
          source: 'ios.native',
        });
        forwardingNativeCrash = true;
      }
      try { originalConsoleError(...args); } finally { forwardingNativeCrash = forwarding; }
    };
  }
}