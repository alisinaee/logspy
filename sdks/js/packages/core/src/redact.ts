// Hides secrets in the recorded copy of texts, bodies, URLs and headers. A
// port of packages/logspy/lib/src/rules. Nothing here touches what the app
// sends or receives.
import {
  DEFAULT_REDACT_PATTERNS,
  REDACTED,
  applyPatterns,
  buildKeySet,
  hideSplitParts,
  isSecretName,
  normalizeKey,
} from './patterns.ts';
import type { LogSpyPattern } from './patterns.ts';

export { REDACTED, buildKeySet, normalizeKey };

export const DEFAULT_REDACTED_HEADERS: readonly string[] = [
  'authorization',
  'proxy-authorization',
  'cookie',
  'set-cookie',
  'x-api-key',
  'x-auth-token',
  'x-access-token',
  'x-csrf-token',
  'x-xsrf-token',
  'x-session-token',
  'x-session-id',
];

export const DEFAULT_REDACTED_KEYS: readonly string[] = [
  'password',
  'passwd',
  'pwd',
  'new_password',
  'old_password',
  'current_password',
  'confirm_password',
  'secret',
  'client_secret',
  'client_assertion',
  'private_key',
  'authorization',
  'cookie',
  'set_cookie',
  'jwt',
  'bearer_token',
  'access_token',
  'refresh_token',
  'id_token',
  'auth_token',
  'session_id',
  'session_token',
  'csrf_token',
  'xsrf_token',
  'token',
  'api_key',
  'apikey',
  'otp',
  'pin',
  'cvv',
  'cvv2',
];

export interface RedactRules {
  redactHeaders?: readonly string[];
  redactBodyKeys?: readonly string[];
  redactQueryParams?: readonly string[];
  redactPatterns?: readonly LogSpyPattern[];
}

/**
 * Every rule of one config: first the secret names, then the text patterns.
 * When a step throws, the whole value becomes `<redacted>`.
 */
export class Scrubber {
  readonly #headers: ReadonlySet<string>;
  readonly #keys: ReadonlySet<string>;
  readonly #params: ReadonlySet<string>;
  readonly #names: ReadonlySet<string>;
  readonly #patterns: ReadonlySet<LogSpyPattern>;

  constructor(rules: RedactRules = {}) {
    const headers = rules.redactHeaders ?? DEFAULT_REDACTED_HEADERS;
    const keys = rules.redactBodyKeys ?? DEFAULT_REDACTED_KEYS;
    const params = rules.redactQueryParams ?? DEFAULT_REDACTED_KEYS;
    this.#headers = new Set(headers.map((name) => name.toLowerCase()));
    this.#keys = buildKeySet(keys);
    this.#params = buildKeySet(params);
    this.#names = buildKeySet([...keys, ...params, ...headers]);
    this.#patterns = new Set(rules.redactPatterns ?? DEFAULT_REDACT_PATTERNS);
  }

  /** Whether the value of `name` in an object or a store is secret. */
  isSecret(name: string): boolean {
    return isSecretName(name, this.#keys);
  }

  /** A text that is not a body: a log line, an error, a route. */
  text(value: string): string {
    return guarded(() => {
      let out = redactUrlsInText(value, this.#params);
      if (/^\s*[{[]/.test(out)) out = redactBody(out, this.#keys);
      return applyPatterns(out, this.#patterns, this.#names);
    });
  }

  /** The parts of one log call, with what a secret name before them hides. */
  parts(values: readonly unknown[]): unknown[] {
    try {
      return hideSplitParts(values, this.#patterns, this.#names);
    } catch {
      return [REDACTED];
    }
  }

  /** A request or response body. */
  body(value: string, contentType = ''): string {
    return guarded(() =>
      applyPatterns(redactBody(value, this.#keys, contentType), this.#patterns, this.#names),
    );
  }

  /** A URL, absolute or relative. */
  url(value: string): string {
    return guarded(() => {
      let out = redactUrlParts(value, this.#params);
      const cut = out.search(/[?#]/);
      if (cut >= 0) {
        // As the server reads them: `q=password%3Dabc` is a secret too.
        out = out.slice(0, cut) + out.slice(cut).replace(/=([^&#]+)/g, (all, found: string) => {
          const plain = decode(found);
          return plain !== REDACTED && this.#pattern(plain) !== plain ? `=${IN_URL}` : all;
        });
      }
      return this.#pattern(out).replaceAll(REDACTED, IN_URL);
    });
  }

  headers(values: ReadonlyArray<readonly [string, string]>): Array<[string, string]> {
    return values.map(([name, value]) => [
      name,
      this.#headers.has(name.toLowerCase()) || (value !== '' && this.isSecret(name))
        ? REDACTED
        : guarded(() => this.#pattern(redactUrlsInText(value, this.#params))),
    ]);
  }

  /** A copy of `value` with secret names and texts hidden, at any depth. */
  value(value: unknown, depth = 0): unknown {
    if (typeof value === 'string') return this.text(value);
    if (value === null || typeof value !== 'object') return value;
    if (depth > 20) return '…';
    if (Array.isArray(value)) {
      return value.map((item) =>
        // A `[name, value]` pair of a form.
        Array.isArray(item) && item.length === 2 && typeof item[0] === 'string'
          ? [item[0], this.isSecret(item[0]) ? REDACTED : this.value(item[1], depth + 1)]
          : this.value(item, depth + 1),
      );
    }
    const out: Record<string, unknown> = {};
    for (const [name, item] of Object.entries(value)) {
      out[name] = item != null && this.isSecret(name) ? REDACTED : this.value(item, depth + 1);
    }
    return out;
  }

  #pattern(value: string): string {
    return applyPatterns(value, this.#patterns, this.#names);
  }
}

function guarded(run: () => string): string {
  try {
    return run();
  } catch {
    return REDACTED;
  }
}

const IN_URL = '%3Credacted%3E';

function decode(text: string): string {
  try {
    return decodeURIComponent(text.replace(/\+/g, ' '));
  } catch {
    return text;
  }
}

export function redactHeaders(
  headers: Array<[string, string]>,
  redactedHeaders: readonly string[] = DEFAULT_REDACTED_HEADERS,
): Array<[string, string]> {
  const blocked = new Set(redactedHeaders.map((h) => h.toLowerCase()));
  return headers.map(([name, value]) => [
    name,
    blocked.has(name.toLowerCase()) ? REDACTED : value,
  ]);
}

/** A URL, absolute or relative, without its password and secret parameters. */
export function redactUrl(
  rawUrl: string,
  redactedParams: readonly string[] = DEFAULT_REDACTED_KEYS,
): string {
  return redactUrlParts(rawUrl, buildKeySet(redactedParams));
}

function redactUrlParts(url: string, names: ReadonlySet<string>): string {
  // The last `@` before the path, as browsers read it.
  const out = url.replace(
    /^([a-z][a-z0-9+.-]*:)?\/\/([^/?#]*)@/i,
    (all, scheme: string | undefined, user: string) => {
      const colon = user.indexOf(':');
      return colon < 0 ? all : `${scheme ?? ''}//${user.slice(0, colon)}:${IN_URL}@`;
    },
  );
  const cut = out.search(/[?#]/);
  if (cut < 0) return out;
  return (
    out.slice(0, cut) +
    out.slice(cut).replace(/([?#&])([^?#&=]+)=([^&#]+)/g, (all, mark: string, name: string) =>
      names.has(normalizeKey(decode(name))) ? `${mark}${name}=${IN_URL}` : all,
    )
  );
}

/** `text` with the secrets of the URLs quoted in it hidden. */
function redactUrlsInText(text: string, names: ReadonlySet<string>): string {
  let out = text;
  if (out.includes('://') && out.includes('@')) {
    out = out.replace(
      /(https?|wss?):\/\/([^:/?#\s@]+):[^/?#\s@]+@/gi,
      (_, scheme: string, user: string) => `${scheme}://${user}:${REDACTED}@`,
    );
  }
  if (!out.includes('=')) return out;
  return out.replace(
    /([?&#;]([^=?&#;\s'"<>,)]+)=)[^&#;\s'"<>,)]+/g,
    (all, start: string, name: string) =>
      names.has(normalizeKey(decode(name))) ? start + REDACTED : all,
  );
}

/**
 * `body` with the values of secret names replaced. Only JSON, form and
 * multipart text is changed; everything else stays as it is.
 */
export function redactBody(body: string, names: ReadonlySet<string>, contentType = ''): string {
  if (!body || names.size === 0 || body.startsWith('data:')) return body;
  const type = contentType.toLowerCase();
  if (type.startsWith('multipart/')) {
    return body.startsWith('--') ? redactMultipart(body, names) : redactLines(body, names, false);
  }
  // The text's own shape goes before the label. JSON may stand behind a
  // socket.io packet number, as in `42["auth",{…}]`.
  if (/^\uFEFF?\s*(?:\d+(?:\/[^,[{]*,)?\d*)?[[{]/.test(body)) return redactJsonText(body, names);
  if (/^[^=&\s<>{}[\]"]*(?:\[[^\]=&\s]*\])*=/.test(body)) {
    return body.includes('\n') ? redactLines(body, names, true) : redactPairs(body, names);
  }
  if (type.includes('json')) return redactJsonText(body, names);
  if (type.includes('urlencoded')) return redactPairs(body, names);
  return body;
}

// `a=1&password=2`.
function redactPairs(text: string, names: ReadonlySet<string>): string {
  return text
    .split('&')
    .map((pair) => {
      const equals = pair.indexOf('=');
      if (equals < 0 || equals === pair.length - 1) return pair;
      return names.has(normalizeKey(decode(pair.slice(0, equals))))
        ? pair.slice(0, equals + 1) + REDACTED
        : pair;
    })
    .join('&');
}

// `name=value` lines. A secret value with line breaks is dropped up to the
// next field. With `pairs` a line can hold more fields, as in `a=1&password=2`.
function redactLines(text: string, names: ReadonlySet<string>, pairs: boolean): string {
  const out: string[] = [];
  let hiding = false;
  for (const line of text.split('\n')) {
    const match = /^([^=\r\n]{1,128})=/.exec(line);
    if (match) {
      // A file line names the file, not its content.
      hiding = names.has(normalizeKey(match[1])) && !line.startsWith('@', match[0].length);
      if (hiding) {
        out.push(match[0] + REDACTED);
        continue;
      }
    } else if (hiding) {
      continue;
    }
    const kept = pairs ? redactPairs(line, names) : line;
    // The value may go on in the next line.
    if (kept !== line) hiding = kept.endsWith(REDACTED);
    out.push(kept);
  }
  return out.join('\n');
}

// A raw multipart body. File parts carry a `filename` and are not matched.
function redactMultipart(text: string, names: ReadonlySet<string>): string {
  return text.replace(
    /((?:^|\r?\n)content-disposition:(?![^\r\n]*\bfilename=)[^\r\n]*\bname="([^"]*)"[^\r\n]*\r?\n(?:[^\r\n]+\r?\n)*\r?\n)([\s\S]*?)(?=\r?\n--|$)/gi,
    (all, head: string, name: string) => (names.has(normalizeKey(name)) ? head + REDACTED : all),
  );
}

const isSpace = (c: string) => c === ' ' || c === '\t' || c === '\n' || c === '\r';

function skipSpace(s: string, from: number): number {
  let i = from;
  while (i < s.length && isSpace(s[i])) i += 1;
  return i;
}

// The index after the string that opens at `start`, or the end of `s`.
function stringEnd(s: string, start: number): number {
  for (let i = start + 1; i < s.length; i += 1) {
    if (s[i] === '\\') i += 1;
    else if (s[i] === '"') return i + 1;
  }
  return s.length;
}

// The index after the value that starts at `start`.
function valueEnd(s: string, start: number): number {
  if (s[start] === '"') return stringEnd(s, start);
  let i = start;
  if (s[start] === '{' || s[start] === '[') {
    let depth = 0;
    while (i < s.length) {
      const c = s[i];
      if (c === '"') {
        i = stringEnd(s, i);
        continue;
      }
      if (c === '{' || c === '[') depth += 1;
      if (c === '}' || c === ']') {
        depth -= 1;
        if (depth === 0) return i + 1;
      }
      i += 1;
    }
    return s.length;
  }
  while (i < s.length && !isSpace(s[i]) && s[i] !== ',' && s[i] !== '}' && s[i] !== ']') i += 1;
  return i;
}

// Splices the text instead of parsing it, so key order, numbers and spacing
// survive, and cut-off JSON is still covered.
function redactJsonText(s: string, names: ReadonlySet<string>): string {
  let out = '';
  let copied = 0;
  let i = 0;
  while (i < s.length) {
    i = s.indexOf('"', i);
    if (i < 0) break;
    const end = stringEnd(s, i);
    const colon = skipSpace(s, end);
    if (s[colon] !== ':') {
      i = end;
      continue;
    }
    let key = s.slice(i + 1, end - 1);
    if (key.includes('\\')) {
      try {
        key = JSON.parse(s.slice(i, end)) as string;
      } catch {
        // Keep the text as it stands.
      }
    }
    const value = skipSpace(s, colon + 1);
    const stop = names.has(normalizeKey(key)) && value < s.length ? valueEnd(s, value) : value;
    if (stop === value) {
      i = colon + 1;
      continue;
    }
    out += `${s.slice(copied, value)}"${REDACTED}"`;
    copied = stop;
    i = stop;
  }
  return copied === 0 ? s : out + s.slice(copied);
}

export function redactJsonValue(
  value: unknown,
  redactedKeys: readonly string[] = DEFAULT_REDACTED_KEYS,
  seen: WeakSet<object> = new WeakSet(),
): unknown {
  if (value === null || typeof value !== 'object') {
    return value;
  }
  if (seen.has(value)) {
    return '[Circular]';
  }
  seen.add(value);
  if (Array.isArray(value)) {
    return value.map((item) => redactJsonValue(item, redactedKeys, seen));
  }
  const blocked = buildKeySet(redactedKeys);
  const out: Record<string, unknown> = {};
  for (const [k, v] of Object.entries(value as Record<string, unknown>)) {
    out[k] = blocked.has(normalizeKey(k))
      ? REDACTED
      : redactJsonValue(v, redactedKeys, seen);
  }
  return out;
}
