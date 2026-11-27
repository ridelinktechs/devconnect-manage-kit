// ---- URL classification (app vs library) ----

const libraryDomains = [
  'firebaseio.com', 'googleapis.com', 'firebase.google.com',
  'firebaseinstallations.googleapis.com', 'fcmregistrations.googleapis.com',
  'crashlyticsreports-pa.googleapis.com', 'firebaseremoteconfig.googleapis.com',
  'google-analytics.com', 'analytics.google.com', 'googletagmanager.com',
  'app-measurement.com', 'doubleclick.net',
  'facebook.com', 'graph.facebook.com', 'fbcdn.net',
  'sentry.io', 'bugsnag.com', 'instabug.com',
  'segment.io', 'segment.com', 'mixpanel.com', 'amplitude.com',
  'appsflyer.com', 'adjust.com', 'branch.io',
  'codepush.appcenter.ms', 'appcenter.ms',
  'clients3.google.com', 'clients4.google.com',
  'connectivitycheck', 'generate_204',
];

export function classifyUrl(url: string): string {
  try {
    const lower = url.toLowerCase();
    for (const domain of libraryDomains) {
      if (lower.includes(domain)) return 'library';
    }
    if (lower.includes('/generate_204') || lower.includes('connectivitycheck')) return 'system';
  } catch (_) {}
  return 'app';
}

/**
 * Request headers (a Headers object, an array of pairs or a plain object)
 * as a plain object with lowercase names, read without touching the
 * caller's object. Nested Map/List values are kept verbatim — the desktop
 * inspector JSON-encodes them for display; `String(v)` on a
 * `{ apiKey: 'xxx' }` value would give the unrecoverable `[object Object]`.
 */
export function readHeaders(src: any): Record<string, unknown> {
  const out: Record<string, unknown> = {};
  if (!src) return out;
  if (typeof Headers !== 'undefined' && src instanceof Headers) {
    src.forEach((v: string, k: string) => (out[k.toLowerCase()] = v));
  } else if (Array.isArray(src)) {
    for (const [k, v] of src) out[String(k).toLowerCase()] = v;
  } else if (typeof src === 'object') {
    for (const [k, v] of Object.entries(src)) out[k.toLowerCase()] = v;
  }
  return out;
}
