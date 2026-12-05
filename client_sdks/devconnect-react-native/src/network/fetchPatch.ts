import type { DevConnect } from '../client';
import { generateId, truncateUtf8 } from '../core/util';
import { MAX_IMAGE_SIZE, MAX_READ_SIZE, dataUrl, describeBody, isTextType, textBody } from './bodies';
import { ABORTED_BY_BREAKPOINT, applyEdits, holdAtBreakpoint, matchBreakpoint } from './breakpoints';
import { rememberRequest, takeReplayOf } from './replay';
import { classifyUrl, readHeaders } from './requestInfo';

  // ---- Fetch interceptor ----

export function patchFetch(dc: DevConnect): void {
  const originalFetch = (globalThis as any).fetch;
  dc.originalFetch = originalFetch;

  (globalThis as any).fetch = async function (input: RequestInfo | URL, init?: RequestInit): Promise<Response> {
    const replayOf = takeReplayOf();
    const requestId = generateId();
    const startTime = Date.now();

    let method: string;
    if (init?.method) {
      method = init.method.toUpperCase();
    } else if (typeof Request !== 'undefined' && input instanceof Request) {
      method = (input as Request).method.toUpperCase();
    } else {
      method = 'GET';
    }

    let url: string;
    if (typeof input === 'string') {
      url = input;
    } else if (input instanceof URL) {
      url = input.toString();
    } else if (typeof Request !== 'undefined' && input instanceof Request) {
      url = input.url;
    } else {
      url = (input as any)?.url ?? String(input);
    }

    // AWS SDK v3 (@aws-sdk/fetch-http-handler) calls `fetch(request)` where
    // `request` is a fully-built Request object — init is undefined in that
    // case. All headers (including X-Amz-Date, Authorization added by the
    // signer middleware) are inside request.headers by the time fetch is
    // invoked. We must read from request, not init.
    const isRequestInput =
      typeof Request !== 'undefined' && input instanceof Request;
    // `unknown` (not `string`) because user-supplied fetch headers can
    // be arrays/objects (e.g. `headers: { map: { apiKey: 'x' } }`).
    // We pass them through verbatim so the desktop inspector can
    // JSON-render them instead of seeing the literal `[object Object]`.
    // The caller's init is only read: it may be frozen or reused.
    let reqHeaders: Record<string, unknown>;
    let finalBody: any;

    if (isRequestInput) {
      const r = input as Request;
      reqHeaders = readHeaders(r.headers);
      try {
        finalBody = await r.clone().text();
      } catch (_) {
        finalBody = undefined;
      }
    } else {
      reqHeaders = readHeaders(init?.headers);
      finalBody = init?.body;
    }

    const shown = describeBody(finalBody, dc.config.maxBodyBytes);
    const requestBody = shown.body;
    const flags = { bodyReplayable: shown.replayable, ...(shown.truncated ? { bodyTruncated: true } : {}), ...(replayOf ? { replayOf } : {}) };
    rememberRequest(requestId, { method, url, headers: reqHeaders, body: finalBody });
    const source = classifyUrl(url);
    dc.send('client:network:request_start', { requestId, method, url, startTime, requestHeaders: reqHeaders, requestBody, source, via: 'fetch', ...flags });
    const fail = (error: any) => dc.send('client:network:request_complete', {
      requestId, method, url, statusCode: 0, startTime,
      endTime: Date.now(), duration: Date.now() - startTime,
      requestHeaders: reqHeaders, requestBody, error: error?.message ?? String(error), source,
      via: 'fetch', ...flags,
    });

    // A desktop breakpoint can hold the request, edit it or abort it.
    let callInput: any = input;
    let callInit: RequestInit | undefined = init;
    const bodyEditable = finalBody == null || (typeof finalBody === 'string' && !shown.truncated);
    const atRequest = matchBreakpoint(dc, method, url, 'request');
    if (atRequest) {
      const original = { method, url, headers: reqHeaders, body: bodyEditable ? finalBody ?? null : requestBody };
      const resume = await holdAtBreakpoint(dc, atRequest, 'request', requestId, original);
      if (resume.action === 'abort') {
        fail(ABORTED_BY_BREAKPOINT);
        throw new TypeError(ABORTED_BY_BREAKPOINT);
      }
      if (resume.request) {
        const edit = applyEdits(original, resume.request, bodyEditable);
        const base: RequestInit = isRequestInput ? { signal: (input as Request).signal, credentials: (input as Request).credentials } : { ...init };
        ({ method, url } = edit);
        reqHeaders = edit.headers;
        callInput = url;
        callInit = { ...base, method, headers: edit.headers as Record<string, string>, body: bodyEditable ? edit.body ?? undefined : init?.body ?? finalBody };
      }
    }

    // Track this fetch so the XHR interceptor (which fires on RN's
    // internal XHR transport for the same call) can dedup against us.
    const fetchKey = `${method}\0${url}`;
    dc.fetchInFlight.set(fetchKey, (dc.fetchInFlight.get(fetchKey) ?? 0) + 1);
    const settle = () => {
      const currentCount = dc.fetchInFlight.get(fetchKey) ?? 0;
      if (currentCount <= 1) {
        dc.fetchInFlight.delete(fetchKey);
      } else {
        dc.fetchInFlight.set(fetchKey, currentCount - 1);
      }
    };

    // A desktop mock rule answers instead of the network (lazy require: that module
    // imports this one). A broken rule must never break the app's request.
    const mockServer = require('../interceptors/network/mockServerInterceptor');
    let mockRule: any = null;
    try { mockRule = mockServer.findMockMatch(method, url, reqHeaders, { currentDeviceId: dc._session?.deviceId ?? dc.deviceId }); } catch (_) {}

    let responsePromise: Promise<Response>;
    dc.fetchStackCount++;
    try {
      responsePromise = mockRule
        ? mockedFetch(dc, mockRule, requestId, method, url, mockServer)
        : originalFetch(callInput, callInit);
    } catch (err: any) {
      fail(err);
      settle();
      throw err;
    } finally {
      dc.fetchStackCount--;
    }

    try {
      let response = await responsePromise;
      const atResponse = matchBreakpoint(dc, method, url, 'response');
      if (atResponse) {
        response = await pauseResponse(dc, atResponse, requestId, { method, url, headers: reqHeaders, body: requestBody }, response);
      }
      const resHeaders: Record<string, string> = {};
      response.headers.forEach((v: string, k: string) => (resHeaders[k] = v));

      const report = (responseBody?: any, truncated = false) => dc.send('client:network:request_complete', {
        requestId, method, url, statusCode: response.status, startTime,
        endTime: Date.now(), duration: Date.now() - startTime,
        requestHeaders: reqHeaders, responseHeaders: resHeaders, requestBody, responseBody, source,
        via: 'fetch', ...flags, ...(truncated ? { bodyTruncated: true } : {}),
      });
      const type = (response.headers.get('content-type') ?? '').toLowerCase();
      const size = Number(response.headers.get('content-length'));
      if (type.includes('event-stream')) {
        report('<stream>');
      } else if (isTextType(type) || (!type && !(size > MAX_READ_SIZE))) {
        response.clone().text().then((text) => {
          const { body, truncated } = textBody(text, dc.config.maxBodyBytes);
          report(body, truncated);
        }, () => report());
      } else if (!type) {
        report(`<${size} bytes>`);
      } else {
        const mime = type.split(';')[0].trim();
        response.clone().blob().then(async (blob: any) => report(mime.startsWith('image/') && blob.size <= MAX_IMAGE_SIZE
          ? await dataUrl(blob, mime)
          : `<${blob.size} bytes>`)).catch(() => report());
      }
      settle();
      return response;
    } catch (error: any) {
      fail(error);
      settle();
      throw error;
    }
  };
}

/** A mock rule's answer, as a dead or slow network would give it under the desktop's throttle. */
async function mockedFetch(dc: DevConnect, rule: any, requestId: string, method: string, url: string, mockServer: any): Promise<Response> {
  if (dc._throttle.offline) throw new TypeError('Network request failed');
  if (dc._throttle.latencyMs > 0) await new Promise((resolve) => setTimeout(resolve, dc._throttle.latencyMs));
  return mockServer.buildMockResponse(rule, requestId, { url, method });
}

/**
 * Holds [response] at a desktop breakpoint: the original goes on, an edited
 * one replaces it, or the fetch fails (abort). A text body that fits in
 * maxBodyBytes can be edited; a longer one is shown cut, a binary one as
 * its size, and either is kept. An event stream never ends: not held.
 */
async function pauseResponse(
  dc: DevConnect,
  rule: any,
  requestId: string,
  request: Record<string, any>,
  response: Response,
): Promise<Response> {
  const type = (response.headers.get('content-type') ?? '').toLowerCase();
  if (type.includes('event-stream')) return response;
  const headers: Record<string, string> = {};
  response.headers.forEach((v: string, k: string) => (headers[k] = v));
  let body: any = `<${Number(response.headers.get('content-length')) || '?'} bytes>`;
  let editable = false;
  if (!type || isTextType(type)) {
    try {
      const text = await response.clone().text();
      body = truncateUtf8(text, dc.config.maxBodyBytes) ?? text;
      editable = body === text;
    } catch (_) {}
  }
  const original = { status: response.status, headers, body };
  const resume = await holdAtBreakpoint(dc, rule, 'response', requestId, request, original);
  if (resume.action === 'abort') throw new TypeError(ABORTED_BY_BREAKPOINT);
  if (!resume.response) return response;
  const edit = applyEdits(original, resume.response, editable);
  try {
    return new Response(editable ? edit.body : await response.blob(), { status: edit.status, headers: edit.headers });
  } catch (_) {
    return response;
  }
}
