/** A request as it was sent: unmasked headers and the original body object. */
interface RawRequest {
  method: string;
  url: string;
  headers: Record<string, unknown>;
  body: any;
}

const MAX_RAW = 100;
const raw = new Map<string, RawRequest>();
let replayOf: string | undefined;

/** Keeps the last MAX_RAW requests, by requestId, for an exact replay. */
export function rememberRequest(requestId: string, request: RawRequest): void {
  raw.delete(requestId);
  raw.set(requestId, request);
  if (raw.size > MAX_RAW) raw.delete(raw.keys().next().value!);
}

/** The id of the request being replayed, taken by the first fetch/XHR patch that sends it (synchronously). */
export function takeReplayOf(): string | undefined {
  const id = replayOf;
  replayOf = undefined;
  return id;
}

/** A body the desktop only has as a placeholder (`<N bytes>`) or a FormData summary. */
const isPlaceholder = (body: any): boolean =>
  (typeof body === 'string' && /^<[^<>]*>$/.test(body)) || (body !== null && typeof body === 'object' && '_files' in body);

/**
 * `server:network:replay`: sends a captured request again through the app's
 * own (intercepted) fetch, so it shows in the Network tab with `replayOf`.
 * Unedited, it's the request as cached; edited, exactly the payload's
 * method, URL, headers and text body. Returns a rejection reason when it
 * can't be sent.
 */
export function replayRequest(p: Record<string, any>): string | undefined {
  let request = p.edited === true ? undefined : raw.get(p.requestId);
  if (!request) {
    if (typeof p.url !== 'string' || !p.url) return 'error: no url';
    if (p.edited !== true && isPlaceholder(p.body)) return 'body_unavailable';
    request = {
      method: String(p.method ?? 'GET'),
      url: p.url,
      headers: p.headers && typeof p.headers === 'object' ? p.headers : {},
      body: p.body == null || typeof p.body === 'string' ? p.body : JSON.stringify(p.body),
    };
  }
  const method = request.method.toUpperCase();
  replayOf = typeof p.requestId === 'string' ? p.requestId : undefined;
  try {
    fetch(request.url, {
      method,
      headers: request.headers as Record<string, string>,
      body: method === 'GET' || method === 'HEAD' ? undefined : request.body,
    }).catch(() => {}); // the failure is reported like any other request
    return undefined;
  } catch (e: any) {
    return `error: ${e?.message ?? String(e)}`;
  } finally {
    replayOf = undefined;
  }
}
