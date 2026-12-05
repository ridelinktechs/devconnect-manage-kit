import { safeString, truncateUtf8 } from '../core/util';

/** Text bodies longer than this are sent unparsed: the desktop parses them off its UI thread. */
const MAX_PARSE_SIZE = 1_048_576;

/** Captured text bodies are cut to this many UTF-8 bytes unless `maxBodyBytes` says otherwise. */
export const DEFAULT_MAX_BODY_BYTES = 256 * 1024;

/** Response bodies of no stated type bigger than this aren't read: only their size is reported. */
export const MAX_READ_SIZE = 10 * MAX_PARSE_SIZE;

/** Images up to this many bytes are sent for the desktop to show; bigger ones by their size. */
export const MAX_IMAGE_SIZE = MAX_PARSE_SIZE;

/** Binary bodies as `<N bytes>`; anything else unchanged. */
export function capBody(body: any): any {
  return body instanceof ArrayBuffer || ArrayBuffer.isView(body) ? `<${body.byteLength} bytes>` : body;
}

/** [text] parsed when it's JSON, unless it's longer than MAX_PARSE_SIZE. */
export function parseBody(text: string): any {
  if (text.length > MAX_PARSE_SIZE) return text;
  try { return JSON.parse(text); } catch (_) { return text; }
}

/** [text] for the desktop: cut past [maxBytes] (`truncated`), else parsed when it's JSON. */
export function textBody(text: string, maxBytes: number): { body: any; truncated: boolean } {
  const cut = truncateUtf8(text, maxBytes);
  return cut === null ? { body: parseBody(text), truncated: false } : { body: cut, truncated: true };
}

/**
 * What the desktop is shown for a request body. Only text that fits is the
 * exact body (`replayable`); a FormData summary, a binary placeholder or a
 * cut text is not.
 */
export function describeBody(body: any, maxBytes: number): { body: any; replayable: boolean; truncated: boolean } {
  if (body == null) return { body: undefined, replayable: true, truncated: false };
  if (typeof body === 'string') {
    const { body: shown, truncated } = textBody(body, maxBytes);
    return { body: shown, replayable: !truncated, truncated };
  }
  let shown: any;
  try {
    if (typeof FormData !== 'undefined' && body instanceof FormData) shown = summarizeFormData(body);
    else if (capBody(body) !== body) shown = capBody(body);
    else if (typeof Blob !== 'undefined' && body instanceof Blob) shown = `<${body.size} bytes>`;
    else shown = parseBody(safeString(body));
  } catch (_) {
    shown = '<body>';
  }
  return { body: shown, replayable: false, truncated: false };
}

/** A FormData's fields, with files as `{ key, filename, type, size }`. RN's FormData has getParts(), not entries(). */
export function summarizeFormData(form: any): Record<string, any> {
  const pairs: Array<[string, any]> = typeof form.getParts === 'function'
    ? form.getParts().map((part: any) => [part.fieldName, 'string' in part ? part.string : part])
    : Array.isArray(form._parts) ? form._parts : typeof form.entries === 'function' ? [...form.entries()] : [];
  const fields: Record<string, any> = {};
  const files: any[] = [];
  for (const [key, value] of pairs) {
    if (value && typeof value === 'object') {
      files.push({ key, filename: value.name ?? value.filename ?? 'unknown', type: value.type ?? value.contentType ?? 'unknown', size: value.size ?? value.length });
    } else {
      fields[key] = value;
    }
  }
  return { ...fields, ...(files.length ? { _files: files, _contentType: 'multipart/form-data' } : {}) };
}

/** Whether a body of this (lowercase) content type is text, which is sent as text (up to maxBodyBytes). */
export function isTextType(type: string): boolean {
  return /json|xml|javascript|x-www-form-urlencoded|graphql|^text\//.test(type);
}

/** [blob] as a `data:` URL of type [mime], for the desktop to show. */
export function dataUrl(blob: any, mime: string): Promise<string> {
  return new Promise((resolve, reject) => {
    const reader = new (globalThis as any).FileReader();
    reader.onload = () => {
      const url = String(reader.result);
      resolve(`data:${mime};base64,${url.slice(url.indexOf(',') + 1)}`);
    };
    reader.onerror = () => reject(reader.error);
    reader.readAsDataURL(blob);
  });
}
