/** Pure logic of the report pages: URL filters, texts, stacks and Markdown. */

export const RANGES = ['24h', '7d', '30d'];
export const STATUSES = ['open', 'resolved', 'ignored'];
export const KINDS = ['error', 'request'];
export const SORTS = ['last', 'first', 'count', 'devices'];
export const PAGE_SIZE = 50;

const DEFAULTS = {
  project: '',
  range: '7d',
  status: 'open',
  kind: '',
  q: '',
  version: '',
  os: '',
  sort: 'last',
  offset: 0,
};

const oneOf = (value, list, fallback) =>
  list.includes(value) ? value : fallback;

/** The filters an address names; anything unknown falls back to the default. */
export const readFilters = (params) => {
  const get = (key) => params.get(key) || DEFAULTS[key];
  return {
    project: get('project'),
    range: oneOf(get('range'), RANGES, DEFAULTS.range),
    status: oneOf(get('status'), STATUSES, DEFAULTS.status),
    kind: oneOf(get('kind'), KINDS, ''),
    q: get('q'),
    version: get('version'),
    os: get('os'),
    sort: oneOf(get('sort'), SORTS, DEFAULTS.sort),
    offset: Math.max(0, Math.floor(Number(get('offset'))) || 0),
  };
};

/** A new query with `patch` applied; defaults stay out of the address. */
export const writeFilters = (params, patch) => {
  const next = new URLSearchParams(params);
  // Any other change starts again on the first page.
  if (!('offset' in patch)) next.delete('offset');
  Object.entries(patch).forEach(([key, value]) => {
    if (!value || value === DEFAULTS[key]) next.delete(key);
    else next.set(key, String(value));
  });
  return next;
};

/** The query of a saved view: the filters only, never other parts of the address. */
export const filterQuery = (params) => {
  const f = readFilters(params);
  return writeFilters(new URLSearchParams(), {
    project: f.project,
    range: f.range,
    status: f.status,
    kind: f.kind,
    q: f.q,
    version: f.version,
    os: f.os,
    sort: f.sort,
  }).toString();
};

export const hasNarrowing = (f) =>
  !!(f.project || f.kind || f.q.trim() || f.version || f.os);

export const CLEARED = {
  project: '',
  kind: '',
  q: '',
  version: '',
  os: '',
};

/** How a figure changed. `percent` is null when there is nothing to divide by. */
export const change = (current, previous) => {
  if (current === previous) return { direction: 'same', percent: null };
  const direction = current > previous ? 'up' : 'down';
  if (!previous) return { direction, percent: null };
  const percent = Math.round((Math.abs(current - previous) / previous) * 100);
  if (percent === 0) return { direction: 'same', percent: null };
  return { direction, percent };
};

const RANGE_WORDS = { '24h': '24 hours', '7d': '7 days', '30d': '30 days' };

export const changeText = (current, previous, range) => {
  const { direction, percent } = change(current, previous);
  const before = `the ${RANGE_WORDS[range]} before`;
  if (direction === 'same') return `Same as ${before}`;
  const arrow = direction === 'up' ? '↑' : '↓';
  if (percent === null) return `${arrow} None in ${before}`;
  const word = direction === 'up' ? 'more' : 'less';
  return `${arrow} ${percent}% ${word} than ${before}`;
};

/** `3 minutes ago`, in the given language. */
export const relativeTime = (time, now, locale = 'en') => {
  const seconds = Math.round((time - now) / 1000);
  const format = new Intl.RelativeTimeFormat(locale, { numeric: 'auto' });
  if (Math.abs(seconds) < 45) return format.format(0, 'second');
  const units = [
    ['minute', 60, 60],
    ['hour', 3600, 24],
    ['day', 86400, 30],
    ['month', 2592000, 12],
    ['year', 31536000, Infinity],
  ];
  const [unit, size] = units.find(
    ([, s, limit]) => Math.abs(Math.round(seconds / s)) < limit,
  );
  return format.format(Math.round(seconds / size), unit);
};

/** How long before the error a step happened. */
export const beforeText = (stepTime, errorTime) => {
  const ms = Math.max(0, errorTime - stepTime);
  if (ms < 1000) return `${ms} ms before`;
  if (ms < 60000) return `${(ms / 1000).toFixed(1)} s before`;
  if (ms < 3600000) return `${Math.round(ms / 60000)} min before`;
  return `${Math.round(ms / 3600000)} h before`;
};

export const isNew = (issue, now) => now - issue.firstSeen < 86400000;

const FRAMEWORK =
  /((^|[\s(])dart:|package:flutter\/|package:logspy|main\.dart\.js|<asynchronous suspension>)/;

export const isFrameworkFrame = (line) => FRAMEWORK.test(line);

/** Stack lines, with each run of framework frames folded into one group. */
export const foldStack = (stack) => {
  const groups = [];
  String(stack || '')
    .split('\n')
    .filter((line) => line.trim())
    .forEach((line) => {
      const framework = isFrameworkFrame(line);
      const last = groups[groups.length - 1];
      if (framework && last?.framework) last.lines.push(line);
      else groups.push({ framework, lines: [line] });
    });
  return groups;
};

/** A link target only for http and https; everything else stays text. */
export const safeHttpUrl = (value) => {
  try {
    const url = new URL(value);
    return ['http:', 'https:'].includes(url.protocol) ? url.href : null;
  } catch (e) {
    return null;
  }
};

export const statusText = (status) => (status ? String(status) : 'no answer');

/** A code fence longer than any run of backticks inside it. */
const fenced = (text) => {
  const runs = String(text).match(/`+/g) || [];
  const ticks = '`'.repeat(Math.max(3, ...runs.map((r) => r.length + 1)));
  return `${ticks}\n${text}\n${ticks}`;
};

/** App text on one line, with Markdown, HTML and mentions made inert. */
const inline = (text) =>
  String(text ?? '')
    .replace(/\s+/g, ' ')
    .trim()
    .replace(/[\\`*_[\]<>#|~]/g, '\\$&')
    .replace(/@/g, '@\u200b');

/** A ticket-ready copy of one issue and one of its events. */
export const toMarkdown = (issue, event) => {
  const lines = [
    `## ${inline(issue.title)}`,
    '',
    `- Project: ${inline(issue.project)}`,
    `- Status: ${issue.status}${issue.regressed ? ' (came back)' : ''}`,
    `- Events: ${issue.count}, devices: ${issue.devices}`,
    `- First seen: ${new Date(issue.firstSeen).toISOString()}`,
    `- Last seen: ${new Date(issue.lastSeen).toISOString()}`,
  ];
  if (event) {
    const app = appText(event.app);
    const device = deviceText(event.device);
    if (app) lines.push(`- App: ${inline(app)}`);
    if (device) lines.push(`- Device: ${inline(device)}`);
    if (event.route) lines.push(`- Route: ${inline(event.route)}`);
    lines.push('', '### Message', '', fenced(event.message || ''));
    if (event.request) {
      const r = event.request;
      lines.push(
        '',
        '### Request',
        '',
        fenced(`${r.method} ${r.url}\nStatus: ${statusText(r.status)}`),
      );
    }
    if (event.stack) lines.push('', '### Stack', '', fenced(event.stack));
    if (event.crumbs?.length) {
      lines.push(
        '',
        '### What happened before',
        '',
        fenced(
          event.crumbs
            .map(
              (c) => `${beforeText(c.time, event.time)}  ${c.kind}  ${c.text}`,
            )
            .join('\n'),
        ),
      );
    }
  }
  return `${lines.join('\n')}\n`;
};

/**
 * A refresh that does not move what is being read: rows keep their places and
 * get new numbers, vanished ones leave, and new ones wait to be asked for.
 */
export const keepOrder = (shown, incoming) => {
  const byId = new Map(incoming.map((item) => [item.id, item]));
  const items = shown.filter((i) => byId.has(i.id)).map((i) => byId.get(i.id));
  return { items, waiting: incoming.length - items.length };
};

/** `Pixel 9, Android 16`, whatever parts there are. */
export const deviceText = (device) =>
  [device?.name, [device?.os, device?.osVersion].filter(Boolean).join(' ')]
    .filter(Boolean)
    .join(', ');

/** `Shop 2.4.1 (87)`, whatever parts there are. */
export const appText = (app) =>
  [app?.name, app?.version, app?.build && `(${app.build})`]
    .filter(Boolean)
    .join(' ');
