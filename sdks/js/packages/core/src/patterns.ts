// Secrets found by their shape in any text: tokens, `name=value` pairs, card
// numbers. A port of packages/logspy/lib/src/rules/patterns.dart; both are
// tested with packages/logspy/test/format/vectors.json. No lookbehind: Safari
// before 16.4 cannot read one.

export const REDACTED = '<redacted>';
const REDACTED_IN_URL = '%3Credacted%3E';

export type LogSpyPattern =
  | 'jwt'
  | 'auth_scheme'
  | 'named_value'
  | 'url_userinfo'
  | 'card'
  | 'phone'
  | 'iran_national_id';

/** What is hidden unless the app says otherwise. */
export const DEFAULT_REDACT_PATTERNS: readonly LogSpyPattern[] = [
  'jwt',
  'auth_scheme',
  'named_value',
  'url_userinfo',
  'card',
];

/** Case, `_` and `-` do not count: `access_token` is also `accessToken`. */
export function normalizeKey(key: string): string {
  return key.toLowerCase().replace(/[_-]/g, '');
}

export function buildKeySet(keys: Iterable<string>): Set<string> {
  return new Set(Array.from(keys, normalizeKey));
}

/** Also `auth.token`: the last part of a dotted name counts. */
export function isSecretName(name: string, names: ReadonlySet<string>): boolean {
  if (names.has(normalizeKey(name))) return true;
  const dot = name.lastIndexOf('.');
  return dot >= 0 && names.has(normalizeKey(name.slice(dot + 1)));
}

/**
 * `text` with what `patterns` find replaced. `names` are normalized secret
 * names. A `data:` URL is left as it is.
 */
export function applyPatterns(
  text: string,
  patterns: ReadonlySet<LogSpyPattern>,
  names: ReadonlySet<string>,
): string {
  if (!text || patterns.size === 0 || text.startsWith('data:')) return text;
  if (!text.includes(';base64,')) return applyAll(text, patterns, names);
  const dataUrl = /data:[\w/+.-]{0,100};base64,[A-Za-z0-9+/=]*/g;
  let out = '';
  let from = 0;
  for (const match of text.matchAll(dataUrl)) {
    const start = match.index ?? 0;
    out += applyAll(text.slice(from, start), patterns, names) + match[0];
    from = start + match[0].length;
  }
  return out + applyAll(text.slice(from), patterns, names);
}

function applyAll(
  text: string,
  patterns: ReadonlySet<LogSpyPattern>,
  names: ReadonlySet<string>,
): string {
  let out = text;
  if (patterns.has('jwt')) out = hideJwt(out);
  if (patterns.has('auth_scheme')) out = hideAuthScheme(out);
  if (patterns.has('named_value')) out = hideNamedValues(out, names);
  if (patterns.has('url_userinfo') && out.includes('://')) {
    out = out.replace(
      /:\/\/([^:/?#\s@"'<>]*):[^/?#\s"']*@/g,
      (_, user: string) => `://${user}:${REDACTED}@`,
    );
  }
  return hideNumbers(out, patterns);
}

/**
 * The parts of one log call with the value after a secret name replaced, as in
 * `console.log('token:', token)`. Nothing, `true`, `false` and `''` stay.
 */
export function hideSplitParts(
  parts: readonly unknown[],
  patterns: ReadonlySet<LogSpyPattern>,
  names: ReadonlySet<string>,
): unknown[] {
  if (parts.length < 2 || !patterns.has('named_value')) return [...parts];
  const formatted = formatHides(parts, names);
  return parts.map((part, i) =>
    i > 0 && !saysNothing(part) && (formatted.has(i) || namesNext(parts[i - 1], names))
      ? REDACTED
      : part,
  );
}

const saysNothing = (value: unknown): boolean =>
  value === null || value === undefined || typeof value === 'boolean' || value === '';

// `console.log('user %s token: %s', name, token)`: which parts fill a place
// that stands right after a secret name.
function formatHides(parts: readonly unknown[], names: ReadonlySet<string>): Set<number> {
  const hidden = new Set<number>();
  const format = parts[0];
  if (typeof format !== 'string' || !format.includes('%')) return hidden;
  let next = 1;
  for (const match of format.matchAll(/%(?:%|[sdifoOc])/g)) {
    if (match[0] === '%%') continue;
    const before = format.slice(0, match.index).replace(/["'\\]+$/, '');
    if (/[:=]\s*$/.test(before) && namesNext(before, names)) hidden.add(next);
    next += 1;
  }
  return hidden;
}

// `token`, `my password =`, `got accessToken: `.
function namesNext(part: unknown, names: ReadonlySet<string>): boolean {
  if (typeof part !== 'string') return false;
  const text = part.trim();
  let end = text.length;
  if (end === 0) return false;
  const last = text[end - 1];
  const separated = last === ':' || last === '=';
  if (separated) end = nameEnd(text, end - 1);
  let start = end;
  while (start > 0 && end - start <= 128 && isNameChar(text.charCodeAt(start - 1))) start -= 1;
  if (start === end) return false;
  // Without a `:` or `=`, only the name on its own: not `refresh the token`.
  if (!separated && start > 0) return false;
  return isSecretName(text.slice(start, end), names);
}

const TAB = 0x09;
const NEWLINE = 0x0a;
const RETURN = 0x0d;
const SPACE = 0x20;
const QUOTE = 0x22;
const APOSTROPHE = 0x27;
const DOT = 0x2e;
const BACKSLASH = 0x5c;

const isBlank = (c: number) => c === SPACE || c === TAB;
const isDigit = (c: number) => c >= 0x30 && c <= 0x39;
const isLetter = (c: number) => (c | 0x20) >= 0x61 && (c | 0x20) <= 0x7a;
const isAlnum = (c: number) => isDigit(c) || isLetter(c);
// A base64url character.
const isToken = (c: number) => isAlnum(c) || c === 0x5f || c === 0x2d;
const isNameChar = (c: number) => isToken(c) || c === DOT;

// Where the name before the separator ends: before blanks and the quote of
// `"name":` or `\"name\":`.
function nameEnd(s: string, separator: number): number {
  let j = separator - 1;
  while (j >= 0 && isBlank(s.charCodeAt(j))) j -= 1;
  if (j >= 0 && (s.charCodeAt(j) === QUOTE || s.charCodeAt(j) === APOSTROPHE)) {
    j -= 1;
    while (j >= 0 && s.charCodeAt(j) === BACKSLASH) j -= 1;
  }
  return j + 1;
}

// Splices replacements into a text without copying it when there are none.
class Edit {
  readonly #text: string;
  #out = '';
  #copied = 0;

  constructor(text: string) {
    this.#text = text;
  }

  replace(start: number, end: number): void {
    this.#out += this.#text.slice(this.#copied, start) + REDACTED;
    this.#copied = end;
  }

  get result(): string {
    return this.#copied === 0 ? this.#text : this.#out + this.#text.slice(this.#copied);
  }
}

function tokenEnd(s: string, from: number): number {
  let i = from;
  while (i < s.length && isToken(s.charCodeAt(i))) i += 1;
  return i;
}

function hideJwt(s: string): string {
  const edit = new Edit(s);
  let from = 0;
  for (;;) {
    const start = s.indexOf('eyJ', from);
    if (start < 0) break;
    from = tokenEnd(s, start);
    if (!s.startsWith('.eyJ', from)) continue;
    let end = tokenEnd(s, from + 1);
    let more = 0;
    // The signature, which may be empty, or the other parts of a JWE.
    while (more < 3 && s.charCodeAt(end) === DOT) {
      end = tokenEnd(s, end + 1);
      more += 1;
    }
    if (more === 0) continue;
    edit.replace(start, end);
    from = end;
  }
  return edit.result;
}

function hideAuthScheme(s: string): string {
  return s.replace(
    /(bearer|basic)( +)([A-Za-z0-9._~+/=-]+)/gi,
    (all: string, scheme: string, space: string, found: string) => {
      // A full stop ends the sentence, not the credential.
      const value = found.replace(/\.+$/, '');
      if (value.length < 8) return all;
      const rest = value.slice(1);
      // Prose such as `Bearer authentication failed` stays.
      const secret = /[0-9._~+/=-]/.test(value) || (/[A-Z]/.test(rest) && /[a-z]/.test(rest));
      return secret ? `${scheme}${space}${REDACTED}${found.slice(value.length)}` : all;
    },
  );
}

// What ends a value without quotes: space, `,` `;` `&` `}` `]` `)`.
const endsBare = (c: number) =>
  c === SPACE ||
  (c >= TAB && c <= RETURN) ||
  c === 0x2c ||
  c === 0x3b ||
  c === 0x26 ||
  c === 0x7d ||
  c === 0x5d ||
  c === 0x29;

// Their value is the whole line.
const WHOLE_LINE = new Set(['authorization', 'proxyauthorization', 'cookie', 'setcookie']);

function hideNamedValues(s: string, names: ReadonlySet<string>): string {
  const edit = new Edit(s);
  const { length } = s;
  for (let i = 0; i < length; i += 1) {
    const separator = s.charCodeAt(i);
    if (separator !== 0x3a && separator !== 0x3d) continue;
    // The scheme of a URL.
    if (separator === 0x3a && s.startsWith('//', i + 1)) continue;

    // The name, backwards: `name=`, `name :`, `"name":`, `\"name\":`.
    const nameStop = nameEnd(s, i);
    let j = nameStop - 1;
    while (j >= 0 && nameStop - j <= 128 && isNameChar(s.charCodeAt(j))) j -= 1;
    const nameStart = j + 1;
    if (nameStart === nameStop) continue;
    let name = s.slice(nameStart, nameStop);
    if (!isSecretName(name, names)) continue;
    name = name.slice(name.lastIndexOf('.') + 1);

    let start = i + 1;
    while (start < length && isBlank(s.charCodeAt(start))) start += 1;
    let quote = start;
    while (quote < length && s.charCodeAt(quote) === BACKSLASH) quote += 1;
    const mark = s.charCodeAt(quote);
    if (mark === QUOTE || mark === APOSTROPHE) {
      const from = quote + 1;
      const end = closingQuote(s, from, mark, quote - start);
      if (end > from && !s.startsWith(REDACTED, from) && !/^%[sdifoOc]$/.test(s.slice(from, Math.min(end, from + 3)))) {
        edit.replace(from, end);
        i = end - 1;
      }
      continue;
    }
    if (start >= length) continue;
    if (s.startsWith(REDACTED, start) || s.startsWith(REDACTED_IN_URL, start)) continue;

    const first = s.charCodeAt(start);
    let end = start;
    // `?cookie=a&page=1` is a query, where the value ends at the `&`.
    const before = nameStart > 0 ? s[nameStart - 1] : '';
    const inQuery = separator === 0x3d && (before === '?' || before === '&');
    if (first === 0x7b || first === 0x5b) {
      end = blockEnd(s, start);
      // Nothing in it.
      if (end - start <= 2) continue;
    } else if (!inQuery && WHOLE_LINE.has(normalizeKey(name))) {
      while (end < length && s.charCodeAt(end) !== NEWLINE && s.charCodeAt(end) !== RETURN) end += 1;
      while (end > start && isBlank(s.charCodeAt(end - 1))) end -= 1;
    } else {
      while (end < length && !endsBare(s.charCodeAt(end))) end += 1;
    }
    if (end === start) continue;
    const size = end - start;
    // `%s` is the place of a console argument, which is hidden on its own.
    if (size <= 5 && /^(?:null|true|false|%[sdifoOc])$/.test(s.slice(start, end))) continue;
    edit.replace(start, end);
    i = end - 1;
  }
  return edit.result;
}

// Where the quoted value that starts at `from` ends. With `escapes`
// backslashes before its quote, as in JSON inside a string, it ends at a quote
// with that many; a quote inside the value has more.
function closingQuote(s: string, from: number, quote: number, escapes: number): number {
  let slashes = 0;
  for (let i = from; i < s.length; i += 1) {
    const c = s.charCodeAt(i);
    if (c === BACKSLASH) {
      slashes += 1;
      continue;
    }
    if (c === quote && slashes % (2 * escapes + 2) === escapes) return i - escapes;
    slashes = 0;
  }
  return s.length;
}

// The index after the `{…}` or `[…]` that opens at `start`.
function blockEnd(s: string, start: number): number {
  let depth = 0;
  for (let i = start; i < s.length; i += 1) {
    const c = s.charCodeAt(i);
    if (c === QUOTE) {
      i = closingQuote(s, i + 1, QUOTE, 0);
    } else if (c === 0x7b || c === 0x5b) {
      depth += 1;
    } else if (c === 0x7d || c === 0x5d) {
      depth -= 1;
      if (depth === 0) return i + 1;
    }
  }
  return s.length;
}

// Card numbers, phone numbers and national ids.
function hideNumbers(s: string, patterns: ReadonlySet<LogSpyPattern>): string {
  const card = patterns.has('card');
  const phone = patterns.has('phone');
  const national = patterns.has('iran_national_id');
  if (!card && !phone && !national) return s;
  const edit = new Edit(s);
  const { length } = s;
  const letterBefore = (start: number) => {
    if (start === 0) return false;
    const c = s.charCodeAt(start - 1);
    return isLetter(c) || c === DOT;
  };
  // A full stop at the end of a sentence is not a decimal point.
  const letterAfter = (end: number) => {
    if (end >= length) return false;
    const c = s.charCodeAt(end);
    return isLetter(c) || (c === DOT && end + 1 < length && isAlnum(s.charCodeAt(end + 1)));
  };

  let i = 0;
  while (i < length) {
    if (!isDigit(s.charCodeAt(i))) {
      i += 1;
      continue;
    }
    // Digits with single spaces or dashes between them, as groups.
    const start = i;
    const groups: Array<[number, number]> = [];
    let digits = 0;
    let group = i;
    for (;;) {
      while (i < length && isDigit(s.charCodeAt(i))) i += 1;
      groups.push([group, i]);
      digits += i - group;
      const c = s.charCodeAt(i);
      if (i + 1 < length && (c === SPACE || c === 0x2d) && isDigit(s.charCodeAt(i + 1))) {
        i += 1;
        group = i;
        continue;
      }
      break;
    }
    if (digits < 9) continue;
    const end = i;
    const glued = letterBefore(start) || letterAfter(end);
    if (card && !glued && isCard(s, start, end, digits)) {
      edit.replace(start, end);
      continue;
    }
    if (phone && !letterAfter(end)) {
      if (start > 0 && s[start - 1] === '+' && digits <= 15) {
        edit.replace(start - 1, end);
        continue;
      }
      if (!glued && digits === 11 && s.startsWith('09', start)) {
        edit.replace(start, end);
        continue;
      }
    }
    // One group on its own, next to other numbers.
    for (const [from, to] of groups) {
      if (letterBefore(from) || letterAfter(to)) continue;
      const size = to - from;
      if (
        (card && groups.length > 1 && isCard(s, from, to, size)) ||
        (phone && size === 11 && s.startsWith('09', from)) ||
        (national && size === 10 && isNationalId(s, from))
      ) {
        edit.replace(from, to);
      }
    }
  }
  return edit.result;
}

// 13 to 19 digits that start with 2 to 6 and pass the Luhn sum. A time in
// milliseconds starts with 1.
function isCard(s: string, start: number, end: number, digits: number): boolean {
  if (digits < 13 || digits > 19) return false;
  const first = s.charCodeAt(start);
  if (first < 0x32 || first > 0x36) return false;
  let sum = 0;
  let odd = false;
  for (let i = end - 1; i >= start; i -= 1) {
    const c = s.charCodeAt(i);
    if (!isDigit(c)) continue;
    let d = c - 0x30;
    if (odd) d = d * 2 > 9 ? d * 2 - 9 : d * 2;
    sum += d;
    odd = !odd;
  }
  return sum % 10 === 0;
}

function isNationalId(s: string, start: number): boolean {
  let sum = 0;
  let same = true;
  for (let i = 0; i < 9; i += 1) {
    sum += (s.charCodeAt(start + i) - 0x30) * (10 - i);
    same = same && s.charCodeAt(start + i) === s.charCodeAt(start + i + 1);
  }
  if (same) return false;
  const rest = sum % 11;
  return s.charCodeAt(start + 9) - 0x30 === (rest < 2 ? rest : 11 - rest);
}
