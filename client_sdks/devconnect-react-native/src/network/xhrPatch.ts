import type { DevConnect } from '../client';
import { generateId, truncateUtf8 } from '../core/util';
import { MAX_IMAGE_SIZE, dataUrl, describeBody, parseBody, textBody } from './bodies';
import { ABORTED_BY_BREAKPOINT, applyEdits, holdAtBreakpoint, matchBreakpoint } from './breakpoints';
import { rememberRequest, takeReplayOf } from './replay';
import { classifyUrl } from './requestInfo';

/** Response types RN keeps as text (`_response`), which a mock or an edit can stand in for. */
const TEXT_RESPONSE_TYPES = ['', 'text', 'json'];
const DONE = 4;

  // ---- XHR interceptor ----

export function patchXHR(dc: DevConnect): void {
  const OriginalXHR = (globalThis as any).XMLHttpRequest;
  dc.originalXHR = OriginalXHR;

  function PatchedXHR(this: any) {
    const xhr = new OriginalXHR();
    const isFetchXhr = dc.fetchStackCount > 0;
    const replayOf = isFetchXhr ? undefined : takeReplayOf();
    const requestId = generateId();
    let method = 'GET', url = '', startTime = 0;
    let openArgs: any[] = [];
    let reqHeaders: Record<string, string> = {};
    let requestBody: any;
    let flags: Record<string, any> = {};
    /** Why DevConnect itself failed the request (a breakpoint abort): reported as its error. */
    let failure: string | undefined;

    const origOpen = xhr.open.bind(xhr);
    let openedOffline = false;
    xhr.open = (m: string, u: string | URL, ...args: any[]) => {
      method = m.toUpperCase();
      // Coerce URL/Request to a string in case a polyfill accepts them
      url = typeof u === 'string' ? u : (u as any)?.url ?? String(u);
      openArgs = args;
      // Offline throttle: refused right away, like a dead network.
      openedOffline = dc._throttle.offline;
      return origOpen(m, openedOffline ? 'http://127.0.0.1:9' : u as string, ...args);
    };

    const origSetHeader = xhr.setRequestHeader.bind(xhr);
    xhr.setRequestHeader = (n: string, v: string) => { reqHeaders[n] = v; return origSetHeader(n, v); };

    // RN's own state machine lets DevConnect end a request (mock, abort,
    // edited response) the way the network does, firing the app's handlers.
    const setReadyState: ((state: number) => void) | null =
      typeof xhr.setReadyState === 'function' ? xhr.setReadyState.bind(xhr) : null;
    const finish = (status: number, headers: Record<string, string>, body: string) => {
      xhr.status = status;
      xhr.setResponseHeaders?.(headers);
      xhr._response = body;
      xhr._cachedResponse = undefined;
      xhr._hasError = status === 0;
      setReadyState!(DONE);
    };

    const origSend = xhr.send.bind(xhr);
    const sendNow = (body: any) => {
      if (openedOffline) return origSend();
      const { latencyMs } = dc._throttle;
      if (latencyMs > 0) {
        // shortcut: a fetch() aborted during the delay stays pending (RN fires no abort event for an unsent XHR).
        setTimeout(() => { try { if (xhr.readyState === xhr.OPENED) origSend(body); } catch (_) {} }, latencyMs);
        return;
      }
      return origSend(body);
    };

    /** The desktop mock rule answering this request, when RN's XHR can be answered with text. */
    const mockFor = () => {
      if (!setReadyState || openedOffline || !TEXT_RESPONSE_TYPES.includes(xhr.responseType)) return null;
      try {
        const deviceId = dc._session?.deviceId ?? dc.deviceId;
        return require('../interceptors/network/mockServerInterceptor').findMockMatch(method, url, reqHeaders, { currentDeviceId: deviceId });
      } catch (_) {
        return null; // a broken rule must never break the app's request
      }
    };

    /** Sends the request once a breakpoint lets it go (as edited, or failed on abort), or answers it with a mock. */
    const sendLater = async (body: any, bodyEditable: boolean, atRequest: any) => {
      let sendBody = body;
      if (atRequest) {
        const original = { method, url, headers: { ...reqHeaders }, body: bodyEditable ? body ?? null : requestBody };
        const resume = await holdAtBreakpoint(dc, atRequest, 'request', requestId, original);
        if (xhr.readyState !== xhr.OPENED) return; // the app aborted it meanwhile
        if (resume.action === 'abort') {
          failure = ABORTED_BY_BREAKPOINT;
          return finish(0, {}, ABORTED_BY_BREAKPOINT);
        }
        if (resume.request) {
          const edit = applyEdits(original, resume.request, bodyEditable);
          const responseType = xhr.responseType;
          // RN resets an unsent XHR without firing events, so it can be opened again.
          xhr.abort();
          origOpen(edit.method, edit.url, ...openArgs);
          try { xhr.responseType = responseType; } catch (_) {}
          ({ method, url } = edit);
          reqHeaders = {};
          for (const [k, v] of Object.entries(edit.headers)) xhr.setRequestHeader(k, v);
          if (bodyEditable) sendBody = edit.body ?? undefined;
        }
      }
      const rule = mockFor();
      if (!rule) return sendNow(sendBody);
      const mockServer = require('../interceptors/network/mockServerInterceptor');
      if (dc._throttle.latencyMs > 0) await new Promise((resolve) => setTimeout(resolve, dc._throttle.latencyMs));
      await mockServer.mockDelayAndAudit(rule, requestId, { url, method });
      if (xhr.readyState === xhr.OPENED) finish(rule.response.status, mockServer.mockHeaders(rule), rule.response.body);
    };

    xhr.send = (body?: any) => {
      startTime = Date.now();
      const shown = describeBody(body, dc.config.maxBodyBytes);
      requestBody = shown.body;
      flags = { bodyReplayable: shown.replayable, ...(shown.truncated ? { bodyTruncated: true } : {}), ...(replayOf ? { replayOf } : {}) };
      // Skip the start report if the fetch interceptor already
      // covers this call (see handleLoadEnd for the matching skip).
      const xhrKey = `${method}\0${url}`;
      const isFetchRequest = isFetchXhr || (dc.fetchInFlight.get(xhrKey) ?? 0) > 0;
      if (isFetchRequest) return sendNow(body);
      rememberRequest(requestId, { method, url, headers: { ...reqHeaders }, body });
      dc.send('client:network:request_start', { requestId, method, url, startTime, requestHeaders: reqHeaders, requestBody, source: classifyUrl(url), via: 'xhr', ...flags });
      const atRequest = setReadyState && !openedOffline ? matchBreakpoint(dc, method, url, 'request') : null;
      if (atRequest || mockFor()) {
        const bodyEditable = body == null || (typeof body === 'string' && !shown.truncated);
        sendLater(body, bodyEditable, atRequest).catch(() => {});
        return;
      }
      return sendNow(body);
    };

    // Response breakpoints: RN's DONE transition waits for the desktop.
    if (setReadyState && !isFetchXhr) {
      const pauseResponse = async (rule: any) => {
        const text = TEXT_RESPONSE_TYPES.includes(xhr.responseType) && typeof xhr._response === 'string' ? xhr._response : null;
        const shownBody = text === null ? `<${xhr.responseType} body>` : truncateUtf8(text, dc.config.maxBodyBytes) ?? text;
        const editable = text !== null && shownBody === text;
        const original = { status: xhr.status, headers: responseHeaders(xhr), body: shownBody };
        const request = { method, url, headers: reqHeaders, body: requestBody };
        const resume = await holdAtBreakpoint(dc, rule, 'response', requestId, request, original);
        if (resume.action === 'abort') {
          failure = ABORTED_BY_BREAKPOINT;
          return finish(0, {}, ABORTED_BY_BREAKPOINT);
        }
        if (resume.response) {
          const edit = applyEdits(original, resume.response, editable);
          xhr.status = edit.status;
          xhr.setResponseHeaders?.(edit.headers);
          if (editable) {
            xhr._response = edit.body ?? '';
            xhr._cachedResponse = undefined;
          }
        }
        setReadyState(DONE);
      };
      xhr.setReadyState = (state: number) => {
        const answered = state === DONE && !failure && !xhr._aborted && !xhr._hasError && xhr.status > 0;
        const rule = answered ? matchBreakpoint(dc, method, url, 'response') : null;
        if (!rule) return setReadyState(state);
        pauseResponse(rule).catch(() => setReadyState(state));
      };
    }

    const handleLoadEnd = async () => {
      xhr.removeEventListener('loadend', handleLoadEnd);
      // Skip if the fetch interceptor already reported this call —
      // RN 0.85's fetch goes through XHR internally, so without this
      // every fetch would double-fire (once via fetch path, once via
      // XHR path) with different requestIds, which the server
      // cannot merge downstream.
      const xhrKey = `${method}\0${url}`;
      const isFetchRequest = isFetchXhr || (dc.fetchInFlight.get(xhrKey) ?? 0) > 0;
      if (isFetchRequest) {
        return;
      }
      const resHeaders = responseHeaders(xhr);
      let responseBody: any;
      let truncated = false;
      const asText = (text: string) => {
        const shown = textBody(text, dc.config.maxBodyBytes);
        truncated = shown.truncated;
        return shown.body;
      };
      const rt = xhr.responseType;
      if (!rt || rt === 'text' || (rt as string) === '') {
        responseBody = asText(xhr.responseText);
      } else if (rt === 'json') {
        responseBody = xhr.response;
        try {
          const json = JSON.stringify(responseBody);
          if (json && truncateUtf8(json, dc.config.maxBodyBytes) !== null) responseBody = asText(json);
        } catch (_) {}
      } else {
        // Non-text responseType (blob, arraybuffer, ...). If the
        // server's Content-Type looks like JSON or text, try to read
        // it as text — saves the user from seeing `<blob 2852 bytes>`
        // when the server actually sent JSON. We trust the Content-Type
        // to tell us when the body is genuinely binary (image/*, video/*,
        // audio/*, application/octet-stream, ...).
        const ct = (resHeaders['content-type'] ?? '').toLowerCase();
        const isJsonCt = ct.includes('json') || ct.includes('+json');
        const isTextCt = ct.startsWith('text/') || ct === 'application/javascript' || ct === 'application/x-www-form-urlencoded';
        const blob = xhr.response as any;
        const blobSize = blob?.size ?? blob?.byteLength ?? 0;
        if ((isJsonCt || isTextCt) && blob && typeof blob.text === 'function') {
          try {
            const text = await blob.text();
            const cut = truncateUtf8(text, dc.config.maxBodyBytes);
            truncated = cut !== null;
            responseBody = cut ?? (isJsonCt ? parseBody(text) : text);
          } catch (_) {
            responseBody = `<${rt} ${blobSize || '?'} bytes>`;
          }
        } else if (rt === 'blob' && ct.startsWith('image/') && !ct.includes('svg') && blob && blobSize <= MAX_IMAGE_SIZE) {
          responseBody = await dataUrl(blob, ct.split(';')[0].trim()).catch(() => `<${rt} ${blobSize} bytes>`);
        } else {
          responseBody = `<${rt} ${blobSize || xhr.response?.byteLength || '?'} bytes>`;
        }
      }
      dc.send('client:network:request_complete', {
        requestId, method, url, statusCode: xhr.status, startTime,
        endTime: Date.now(), duration: Date.now() - startTime,
        requestHeaders: reqHeaders, responseHeaders: resHeaders, requestBody, responseBody,
        source: classifyUrl(url),
        via: 'xhr',
        ...flags,
        ...(truncated ? { bodyTruncated: true } : {}),
        ...(failure ? { error: failure } : xhr.status === 0 ? { error: 'Network request failed' } : {}),
      });
    };
    xhr.addEventListener('loadend', handleLoadEnd);
    return xhr;
  }
  // The real prototype and statics: `XMLHttpRequest.DONE`, `instanceof` and
  // patches other libraries make to XMLHttpRequest.prototype later still work.
  PatchedXHR.prototype = OriginalXHR.prototype;
  Object.setPrototypeOf(PatchedXHR, OriginalXHR);
  (globalThis as any).XMLHttpRequest = PatchedXHR;
}

/** An XHR's response headers as an object. */
function responseHeaders(xhr: any): Record<string, string> {
  const out: Record<string, string> = {};
  try {
    String(xhr.getAllResponseHeaders() ?? '').split('\r\n').forEach((l: string) => {
      const i = l.indexOf(':');
      if (i > 0) out[l.substring(0, i).trim()] = l.substring(i + 1).trim();
    });
  } catch (_) {}
  return out;
}
