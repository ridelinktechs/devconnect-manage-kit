export function generateId(): string {
  return 'xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx'.replace(/[xy]/g, (c) => {
    const r = (Math.random() * 16) | 0;
    const v = c === 'x' ? r : (r & 0x3) | 0x8;
    return v.toString(16);
  });
}

/** `String(v)` that never throws: a null-prototype object (query-string's `parse` result) has no `toString`. */
export function safeString(v: unknown): string {
  try { return String(v); } catch (_) { return '[object Object]'; }
}

/** JSON.stringify replacer that writes an Error as `{ name, message, stack }` instead of `{}`. */
export function errorReplacer(_key: string, value: unknown): unknown {
  return value instanceof Error ? { name: value.name, message: value.message, stack: value.stack } : value;
}

/**
 * [value] as log metadata: a plain JSON object (Errors as `{ name, message, stack }`),
 * else undefined — the desktop drops a log whose metadata is an array or a string.
 */
export function asMetadata(value: unknown): Record<string, any> | undefined {
  if (value === null || typeof value !== 'object') return undefined;
  try {
    const json = JSON.parse(JSON.stringify(value, errorReplacer));
    return json && typeof json === 'object' && !Array.isArray(json) ? json : undefined;
  } catch (_) {
    return undefined;
  }
}

/** UTF-8 size of the character at [i]: 4 for a surrogate pair, 3 for a lone surrogate (written as U+FFFD). */
function charBytes(s: string, i: number): number {
  const c = s.charCodeAt(i);
  if (c < 0x80) return 1;
  if (c < 0x800) return 2;
  return c >= 0xd800 && c < 0xdc00 && (s.charCodeAt(i + 1) & 0xfc00) === 0xdc00 ? 4 : 3;
}

/** UTF-8 byte count, as TextEncoder would give it (older RN engines have no TextEncoder). */
export function utf8Length(s: string): number {
  let bytes = 0;
  for (let i = 0; i < s.length; i++) {
    const n = charBytes(s, i);
    bytes += n;
    if (n === 4) i++;
  }
  return bytes;
}

/** [s] cut to at most [maxBytes] UTF-8 bytes without splitting a character, or null when it fits. */
export function truncateUtf8(s: string, maxBytes: number): string | null {
  let bytes = 0;
  for (let i = 0; i < s.length; i++) {
    const n = charBytes(s, i);
    if ((bytes += n) > maxBytes) return s.slice(0, i);
    if (n === 4) i++;
  }
  return null;
}
