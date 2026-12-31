/** Pure JS structured search query parser & formatter for Issues. */

export const SEARCH_SUGGESTIONS = [
  { token: 'is:regressed', label: 'Regressed issues' },
  { token: 'kind:error', label: 'Errors only' },
  { token: 'kind:request', label: 'Failed requests' },
  { token: 'os:iOS', label: 'OS filter' },
  { token: 'version:', label: 'App version' },
  { token: 'user:', label: 'User ID' },
  { token: 'tag:', label: 'Tag (key:value)' },
];

/** Split whitespace-separated tokens, preserving quoted values. */
export const tokenize = (raw) => {
  const tokens = [];
  let cur = '';
  let inQuote = false;
  const src = String(raw || '');
  for (const ch of src) {
    if (ch === '"') {
      inQuote = !inQuote;
      continue;
    }
    if (!inQuote && /\s/.test(ch)) {
      if (cur) {
        tokens.push(cur);
        cur = '';
      }
      continue;
    }
    cur += ch;
  }
  if (cur) tokens.push(cur);
  return tokens;
};

/**
 * Parse a Sentry-style search string into structured filter fields plus free text.
 * Supports: is:open|resolved|ignored|regressed, kind:error|request, project:,
 * version:/release:, os:, user:, tag:key:value.
 */
export const parseSearchQuery = (raw) => {
  const out = { text: '' };
  const free = [];
  for (const tok of tokenize(raw)) {
    const colon = tok.indexOf(':');
    if (colon <= 0 || colon === tok.length - 1) {
      free.push(tok);
      continue;
    }
    const key = tok.slice(0, colon).toLowerCase();
    const val = tok.slice(colon + 1);
    if (key === 'is') {
      const lower = val.toLowerCase();
      if (lower === 'regressed') out.regressed = true;
      else if (['open', 'resolved', 'ignored'].includes(lower)) {
        out.status = lower;
      } else {
        free.push(tok);
      }
    } else if (key === 'kind' && (val === 'error' || val === 'request')) {
      out.kind = val;
    } else if (key === 'project') {
      out.project = val;
    } else if (key === 'version' || key === 'release') {
      out.version = val;
    } else if (key === 'os') {
      out.os = val;
    } else if (key === 'user') {
      out.user = val;
    } else if (key === 'tag') {
      out.tag = val;
    } else {
      free.push(tok);
    }
  }
  out.text = free.join(' ');
  return out;
};

const quoteIfNeeded = (v) => (/\s/.test(v) ? `"${v}"` : v);

/** Append or toggle a token cleanly in a search query string. */
export const appendToken = (raw, token) => {
  const base = String(raw || '').trim();
  if (!base) return token;
  if (tokenize(base).includes(token)) return base;
  return `${base} ${token}`;
};

export const formatTagFilter = (key, value) =>
  `tag:${quoteIfNeeded(`${key}:${value}`)}`;
