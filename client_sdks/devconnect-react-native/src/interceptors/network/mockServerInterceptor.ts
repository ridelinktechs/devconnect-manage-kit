import { DevConnect } from '../../client';

/**
 * Mock server rule pushed by the DevConnect desktop.
 * Per spec (Round 4 / 4.2): each rule has match + response, scoped to
 * deviceIds.
 */
export interface MockRule {
  id: string;
  enabled: boolean;
  match: {
    method: string;
    url: string; // regex
    headers?: Record<string, string>;
  };
  response: {
    status: number;
    headers?: Record<string, string>;
    body: string;
    delayMs?: number;
  };
  /** Optional device-scoping. Empty = applies to all devices. */
  scope?: {
    deviceIds?: string[];
  };
  /** ISO timestamp; rule auto-removes after this. */
  expiresAt?: string;
}

/** Marker used to cache invalid-regex results so we don't re-throw on every call. */
const INVALID_URL_REGEX = null as unknown as RegExp;

class MockRuleStore {
  private rules: MockRule[] = [];
  private compiledUrlRegexes: Map<string, RegExp | null> = new Map();
  private compiledHeaderRegexes: Map<string, Map<string, RegExp>> = new Map();

  setRules(rules: MockRule[]) {
    this.rules = rules.filter(r => r.enabled);
    this.compiledUrlRegexes.clear();
    this.compiledHeaderRegexes.clear();
  }

  /**
   * Find the first matching rule for a request. Returns null when no
   * match — caller falls through to the real network.
   *
   * `options.currentDeviceId` is checked against `rule.scope.deviceIds` when
   * present; if the device doesn't match, the rule is skipped. Expired
   * rules (per `rule.expiresAt`) are skipped.
   */
  findMatch(
    method: string,
    url: string,
    headers?: Record<string, string>,
    options: { currentDeviceId?: string } = {},
  ): MockRule | null {
    const now = Date.now();
    for (const rule of this.rules) {
      if (!rule.enabled) continue;
      // Expiration check — skip rules past their TTL.
      if (rule.expiresAt) {
        const ts = Date.parse(rule.expiresAt);
        if (Number.isFinite(ts) && ts <= now) continue;
      }
      // Device-scope check — empty list = applies to all devices.
      if (rule.scope?.deviceIds && rule.scope.deviceIds.length > 0) {
        if (!options.currentDeviceId) continue;
        if (!rule.scope.deviceIds.includes(options.currentDeviceId)) continue;
      }
      if (rule.match.method.toUpperCase() !== method.toUpperCase()) continue;

      // URL regex (cached, including negative results).
      let regex = this.compiledUrlRegexes.get(rule.id);
      if (regex === undefined) {
        try {
          regex = new RegExp(rule.match.url);
        } catch (_) {
          regex = INVALID_URL_REGEX;
        }
        this.compiledUrlRegexes.set(rule.id, regex);
      }
      if (!regex) continue;
      if (!regex.test(url)) continue;

      // Optional header constraints — normalize request keys to lowercase
      // so rule matchers (whose keys may be any case) line up reliably.
      if (rule.match.headers) {
        const reqHeaders: Record<string, string> = {};
        for (const [k, v] of Object.entries(headers ?? {})) {
          reqHeaders[k.toLowerCase()] = v;
        }
        let perRule = this.compiledHeaderRegexes.get(rule.id);
        if (!perRule) {
          perRule = new Map();
          this.compiledHeaderRegexes.set(rule.id, perRule);
        }
        let ok = true;
        for (const [k, v] of Object.entries(rule.match.headers)) {
          let re = perRule.get(k);
          if (!re) {
            try { re = new RegExp(v); }
            catch (_) { re = INVALID_URL_REGEX; }
            perRule.set(k, re as RegExp);
          }
          if (!re) { ok = false; break; }
          const actual = reqHeaders[k.toLowerCase()] ?? '';
          if (!re.test(actual)) { ok = false; break; }
        }
        if (!ok) continue;
      }
      return rule;
    }
    return null;
  }
}

const store = new MockRuleStore();

/**
 * Replace the entire rule list. DevConnect calls this for every
 * `server:mock_rules_update` (the desktop always sends the full list).
 */
export function setMockRules(rules: MockRule[]): void {
  store.setRules(rules);
}

/**
 * Kept for compatibility — a no-op. DevConnect applies the rules the desktop
 * pushes by itself, and its fetch and XHR interceptors answer matching requests.
 */
export function installMockServerInterceptor(): void {}

/**
 * Look up a matching rule for a request, given what the fetch
 * interceptor knows about it.
 */
export function findMockMatch(
  method: string,
  url: string,
  headers?: Record<string, string>,
  options: { currentDeviceId?: string } = {},
): MockRule | null {
  return store.findMatch(method, url, headers, options);
}

/**
 * Build a synthetic `Response` from a rule. Mirrors the spec:
 * "short-circuit with the mock response (delay → emit response with
 * synthetic latency)".
 */
export async function buildMockResponse(
  rule: MockRule,
  requestId: string,
  request?: { url: string; method: string },
): Promise<Response> {
  await mockDelayAndAudit(rule, requestId, request);
  return new Response(rule.response.body, {
    status: rule.response.status,
    statusText: 'OK',
    headers: new Headers(mockHeaders(rule)),
  });
}

/** Waits the rule's delay, then emits `client:mocked_request` so the user knows the response was synthetic. */
export async function mockDelayAndAudit(rule: MockRule, requestId: string, request?: { url: string; method: string }): Promise<void> {
  if (rule.response.delayMs && rule.response.delayMs > 0) {
    await new Promise(resolve => setTimeout(resolve, rule.response.delayMs));
  }
  DevConnect.safeSend('client:mocked_request', {
    ruleId: rule.id,
    url: request?.url,
    method: request?.method,
    status: rule.response.status,
    requestId,
    timestamp: Date.now(),
  });
}

/**
 * A rule's response headers, without `statusText` (not a real header — it
 * belongs on the Response init object) and with `x-devconnect-mock`, which
 * marks the answer as mocked in the Network tab.
 */
export function mockHeaders(rule: MockRule): Record<string, string> {
  const headers: Record<string, string> = {};
  for (const [k, v] of Object.entries(rule.response.headers ?? {})) {
    if (k.toLowerCase() !== 'statustext') headers[k] = String(v);
  }
  headers['x-devconnect-mock'] = rule.id;
  return headers;
}
