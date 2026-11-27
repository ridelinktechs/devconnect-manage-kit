import type { DevConnect } from '../client';
import { generateId } from '../core/util';

export const ABORTED_BY_BREAKPOINT = 'Aborted by DevConnect breakpoint';

interface Rule {
  id: string;
  method: string;
  url: RegExp;
  stage: string;
}

/** What the desktop said to do with a held request or response. */
export interface Resume {
  action: 'continue' | 'abort';
  request?: Record<string, any>;
  response?: Record<string, any>;
}

let rules: Rule[] = [];
const held = new Map<string, (resume: Resume) => void>();

const isObject = (v: unknown): v is Record<string, any> => v !== null && typeof v === 'object' && !Array.isArray(v);

/** `server:breakpoints:update`: replaces the rule list; false when it isn't a list. */
export function setBreakpoints(list: unknown): boolean {
  if (!Array.isArray(list)) return false;
  rules = [];
  for (const r of list) {
    if (!isObject(r) || r.enabled === false || typeof r.urlPattern !== 'string') continue;
    try {
      rules.push({ id: String(r.id), method: String(r.method ?? '*').toUpperCase(), url: new RegExp(r.urlPattern), stage: String(r.stage ?? 'both') });
    } catch (_) {
      // an invalid pattern matches nothing
    }
  }
  return true;
}

/** The rule pausing [method] [url] at [stage]; none while the desktop isn't connected and trusted. */
export function matchBreakpoint(dc: DevConnect, method: string, url: string, stage: 'request' | 'response'): Rule | null {
  if (!dc.connected || !dc._session?.trusted) return null;
  return rules.find((r) => (r.stage === stage || r.stage === 'both') && (r.method === '*' || r.method === method) && r.url.test(url)) ?? null;
}

/**
 * Sends `client:breakpoint:hit` and waits for the desktop's answer. After
 * `breakpointTimeoutMs` the request goes on unchanged and the desktop is
 * told with `client:breakpoint:timeout`.
 */
export function holdAtBreakpoint(
  dc: DevConnect,
  rule: Rule,
  stage: 'request' | 'response',
  requestId: string,
  request: Record<string, any>,
  response?: Record<string, any>,
): Promise<Resume> {
  const hitId = generateId();
  return new Promise((resolve) => {
    const timer = setTimeout(() => {
      held.delete(hitId);
      dc.send('client:breakpoint:timeout', { hitId });
      resolve({ action: 'continue' });
    }, dc.config.breakpointTimeoutMs);
    held.set(hitId, (resume) => {
      clearTimeout(timer);
      held.delete(hitId);
      resolve(resume);
    });
    dc.send('client:breakpoint:hit', { hitId, ruleId: rule.id, stage, requestId, request, ...(response ? { response } : {}) });
  });
}

/** `server:breakpoint:resume`; false when nothing waits under that hitId (it timed out, or never was). */
export function resumeBreakpoint(p: Record<string, any>): boolean {
  const resume = held.get(p.hitId);
  if (!resume) return false;
  resume({
    action: p.action === 'abort' ? 'abort' : 'continue',
    request: isObject(p.request) ? p.request : undefined,
    response: isObject(p.response) ? p.response : undefined,
  });
  return true;
}

/** The desktop is gone: held requests go on unchanged; its rules come again on reconnect. */
export function releaseBreakpoints(): void {
  rules = [];
  for (const resume of [...held.values()]) resume({ action: 'continue' });
}

/**
 * [original] with the desktop's edits applied, field by field, where valid:
 * method/url as non-empty strings, headers as an object, status 200–599,
 * and body (a string, or null for none) only when [bodyEditable].
 */
export function applyEdits<T extends Record<string, any>>(original: T, edit: Record<string, any> | undefined, bodyEditable: boolean): T {
  if (!edit) return original;
  const out: Record<string, any> = { ...original };
  for (const key of Object.keys(original)) {
    const v = edit[key];
    if (key === 'headers') {
      if (isObject(v)) out.headers = Object.fromEntries(Object.entries(v).map(([k, x]) => [k, String(x)]));
    } else if (key === 'body') {
      if (bodyEditable && (typeof v === 'string' || v === null)) out.body = v;
    } else if (key === 'status') {
      if (Number.isInteger(v) && v >= 200 && v <= 599) out.status = v;
    } else if (typeof v === 'string' && v) {
      out[key] = key === 'method' ? v.toUpperCase() : v;
    }
  }
  return out as T;
}
