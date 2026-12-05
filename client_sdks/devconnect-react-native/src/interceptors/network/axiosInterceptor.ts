import { DevConnect, capBody, parseBody } from '../../client';
import { summarizeFormData } from '../../network/bodies';

/**
 * Axios interceptor that auto-captures all requests — when DevConnect's own
 * XHR capture (`autoInterceptXHR`, on by default) is off. With it on, axios
 * requests are already captured as sent (final URL with params, headers
 * added by later interceptors, mocks, breakpoints), so this only tags
 * Firebase / OAuth2 requests in the log instead of reporting them twice.
 *
 * Usage:
 * ```typescript
 * import axios from 'axios';
 * import { setupAxiosInterceptor } from 'devconnect-react-native';
 *
 * // Intercept the default axios instance
 * setupAxiosInterceptor(axios);
 *
 * // Or a custom instance
 * const api = axios.create({ baseURL: 'https://api.example.com' });
 * setupAxiosInterceptor(api);
 * ```
 *
 * Captures:
 * - Request method, URL, headers, body
 * - Response status, headers, body, timing
 * - Errors with response data
 * - Firebase REST API calls
 * - OAuth2 token requests
 */
export function setupAxiosInterceptor(axiosInstance: any): void {
  let requestId = '';

  function generateId(): string {
    return 'xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx'.replace(/[xy]/g, (c) => {
      const r = (Math.random() * 16) | 0;
      const v = c === 'x' ? r : (r & 0x3) | 0x8;
      return v.toString(16);
    });
  }

  /**
   * Coerce an axios `headers` value (AxiosHeaders instance, plain
   * object, or undefined) into a plain object with primitive or
   * nested Map/List values preserved. The desktop inspector
   * JSON-encodes Map/List values for display — flattening them via
   * `String(v)` here would produce the literal `[object Object]` and
   * lose all structure.
   */
  function normalizeHeaders(h: any): Record<string, unknown> {
    if (!h) return {};
    // AxiosHeaders has toJSON() that returns a plain object; use it
    // when available so nested values survive intact.
    if (typeof h.toJSON === 'function') {
      try { return h.toJSON() as Record<string, unknown>; } catch (_) {}
    }
    if (typeof h === 'object') {
      const out: Record<string, unknown> = {};
      for (const [k, v] of Object.entries(h)) out[k] = v;
      return out;
    }
    return {};
  }

  /** The request's URL with baseURL and params, as axios builds it (0.x getUri leaves baseURL out). */
  function fullUrlOf(config: any): string {
    const url = config.url ?? '';
    const baseURL = config.baseURL ?? '';
    try {
      const built = axiosInstance.getUri?.(config);
      if (typeof built === 'string' && built) return /^[a-z][a-z\d+.-]*:/i.test(built) ? built : `${baseURL}${built}`;
    } catch (_) {}
    return url.startsWith('http') ? url : `${baseURL}${url}`;
  }

  // Request interceptor
  axiosInstance.interceptors.request.use(
    (config: any) => {
      try {
        // Detect special request types
        const fullUrl = fullUrlOf(config);
        const url = config.url ?? '';
        let tag: string | undefined;
        if (fullUrl.includes('firebaseio.com') || fullUrl.includes('googleapis.com/identitytoolkit')) {
          tag = 'Firebase';
        } else if (fullUrl.includes('/oauth') || fullUrl.includes('/token') || fullUrl.includes('/authorize')) {
          tag = 'OAuth2';
        }
        if (tag) {
          DevConnect.log(`${tag} request: ${(config.method ?? 'GET').toUpperCase()} ${url}`, tag);
        }
        if (DevConnect.getInstanceSafe()?.originalXHR) return config;

        requestId = generateId();
        const startTime = Date.now();

        // Attach metadata to config
        config._dcRequestId = requestId;
        config._dcStartTime = startTime;

        // Parse request body
        let requestBody: any = undefined;
        if (config.data) {
          try {
            if (typeof config.data === 'string') {
              requestBody = parseBody(config.data);
            } else if (typeof FormData !== 'undefined' && config.data instanceof FormData) {
              requestBody = summarizeFormData(config.data);
            } else {
              requestBody = capBody(config.data);
            }
          } catch (_) {
            requestBody = String(config.data);
          }
        }

        DevConnect.safeSend('client:network:request_start', {
          requestId,
          method: (config.method ?? 'GET').toUpperCase(),
          url: fullUrl,
          startTime,
          // Normalize AxiosHeaders to a plain object — without this, the
          // class instance arrives as a plain object on the WS but its
          // `.toJSON()` quirks can drop nested values in some axios
          // versions. Object.fromEntries keeps nested Map/List values
          // intact for the desktop inspector to JSON-render.
          requestHeaders: normalizeHeaders(config.headers),
          requestBody,
        });
      } catch (_) {}

      return config;
    },
    (error: any) => Promise.reject(error)
  );

  // Response interceptor
  axiosInstance.interceptors.response.use(
    (response: any) => {
      try {
        const config = response.config;
        // Untagged: captured by the XHR patch instead.
        if (!config?._dcRequestId) return response;
        const rid = config._dcRequestId;
        const startTime = config._dcStartTime ?? Date.now();
        const fullUrl = fullUrlOf(config);

        // Response headers — preserve nested Map/List values so the
        // desktop inspector can render them as JSON. Calling String(v)
        // on a `{ apiKey: 'xxx' }` value would produce the literal
        // `[object Object]`, which is unrecoverable downstream.
        const resHeaders: Record<string, unknown> = {};
        if (response.headers) {
          Object.entries(response.headers).forEach(([k, v]) => {
            resHeaders[k] = v;
          });
        }

        DevConnect.safeSend('client:network:request_complete', {
          requestId: rid,
          method: (config.method ?? 'GET').toUpperCase(),
          url: fullUrl,
          statusCode: response.status,
          startTime,
          endTime: Date.now(),
          duration: Date.now() - startTime,
          requestHeaders: normalizeHeaders(config.headers),
          responseHeaders: resHeaders,
          requestBody: capBody(config.data),
          responseBody: capBody(response.data),
        });
      } catch (_) {}

      return response;
    },
    (error: any) => {
      try {
        const config = error.config ?? {};
        if (!config._dcRequestId) return Promise.reject(error);
        const rid = config._dcRequestId;
        const startTime = config._dcStartTime ?? Date.now();
        const fullUrl = fullUrlOf(config);

        DevConnect.safeSend('client:network:request_complete', {
          requestId: rid,
          method: (config.method ?? 'GET').toUpperCase(),
          url: fullUrl,
          statusCode: error.response?.status ?? 0,
          startTime,
          endTime: Date.now(),
          duration: Date.now() - startTime,
          requestHeaders: normalizeHeaders(config.headers),
          responseBody: capBody(error.response?.data),
          error: error.message ?? String(error),
        });
      } catch (_) {}

      return Promise.reject(error);
    }
  );
}
