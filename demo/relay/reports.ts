/**
 * The demo relay's reports: the same endpoints, grouping, field names and
 * limits as the LOGSPY server, kept in localStorage with a much smaller cap.
 * Sample issues are written once, so the page has something to show.
 */

export interface ReportSettings {
  errors: boolean | null;
  requests: boolean | null;
  autoScreenshot?: boolean | null;
  breadcrumbs: number | null;
}

/** The `reports` group of the global settings and of each project. */
export interface ReportFlags {
  global: ReportSettings;
  projects: Record<string, ReportSettings>;
}

export interface ReportResult {
  status: number;
  body: { code: string; data: unknown; success: boolean; message: string };
}

type Kind = 'error' | 'request';
type Status = 'open' | 'resolved' | 'ignored';

interface Named {
  name: string;
  version: string;
}

interface AppInfo extends Named {
  build: string;
}

interface Device {
  id: string;
  name: string;
  os: string;
  osVersion: string;
}

interface Crumb {
  time: number;
  kind: string;
  level: string;
  text: string;
}

interface ReportRequest {
  method: string;
  url: string;
  status: number;
  statusText: string;
  durationMs: number;
}

interface ReportEvent {
  id: string;
  time: number;
  count: number;
  kind: Kind;
  source: string;
  type: string;
  message: string;
  stack: string;
  route: string;
  request?: ReportRequest;
  crumbs: Crumb[];
  tags?: Record<string, string>;
}

interface StoredEvent extends ReportEvent {
  project: string;
  app: AppInfo;
  device: Device;
  user?: string;
  sdk: Named;
}

/** One occurrence, kept after its full event is dropped, so counts stay right. */
interface Hit {
  t: number;
  n: number;
  v: string;
  os: string;
  dn: string;
  d: string;
}

interface StoredIssue {
  id: string;
  project: string;
  kind: Kind;
  title: string;
  culprit: string;
  message: string;
  status: Status;
  regressed: boolean;
  firstSeen: number;
  lastSeen: number;
  lastVersion: string;
  resolvedVersion?: string;
  sample?: boolean;
  hits: Hit[];
  events: StoredEvent[];
}

interface ReportStore {
  seededAt: number;
  issues: StoredIssue[];
  /** Ids of events already counted. */
  seen: string[];
}

export const REPORTS_KEY = 'logspy-relay-reports:v2';
const HOUR = 3_600_000;
const DAY = 24 * HOUR;
const KEEP_MS = 30 * DAY;
const MAX_BODY_BYTES = 256 * 1024;
const MAX_EVENTS_PER_POST = 20;
const POSTS_PER_MINUTE = 120;
// The demo's cap: localStorage is small.
const MAX_ISSUES = 60;
const MAX_HITS_PER_ISSUE = 300;
const MAX_EVENTS_PER_ISSUE = 8;
const MAX_EVENTS = 150;
const MAX_SEEN = 500;

const RANGES: Record<string, { ms: number; bucketMs: number }> = {
  '24h': { ms: DAY, bucketMs: HOUR },
  '7d': { ms: 7 * DAY, bucketMs: 6 * HOUR },
  '30d': { ms: 30 * DAY, bucketMs: DAY },
};

// ---------------------------------------------------------------------------
// Grouping

const UUID = /[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/gi;

export const normalizeMessage = (message: string): string =>
  message
    .replace(/"[^"]*"|'[^']*'/g, '<text>')
    .replace(UUID, '<id>')
    .replace(/\b(?:0x)?[0-9a-f]{8,}\b/gi, '<hex>')
    .replace(/\d+(?:\.\d+)?/g, '<n>');

/** `function (file)` of each frame in the app's own code, without line numbers. */
export function appFrames(stack: string): string[] {
  const out: string[] = [];
  for (const raw of stack.split('\n')) {
    const line = raw.trim();
    const m =
      line.match(/^#\d+\s+(.+?)\s+\((.+?)(?::\d+){0,2}\)$/) ??
      line.match(/^at\s+(.+?)\s+\((.+?)(?::\d+){0,2}\)$/) ??
      line.match(/^([^@\s]*)@(.+?)(?::\d+){1,2}$/);
    if (!m) continue;
    const [, fn, file] = m;
    if (/^(dart:|org-dartlang-sdk:)|package:flutter\/|package:logspy|packages\/(flutter|logspy[^/]*)\/|main\.dart\.js/.test(file)) continue;
    out.push(`${fn} (${file})`);
  }
  return out;
}

export function normalizePath(path: string): string {
  return path
    .split('/')
    .map((part) =>
      /^\d+$/.test(part) ||
      /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(part) ||
      /^[0-9a-f]{8,}$/i.test(part) ||
      /^(?=.*\d)[\w-]{16,}$/.test(part)
        ? ':id'
        : part,
    )
    .join('/');
}

function requestParts(request: ReportRequest): { host: string; path: string } {
  try {
    const url = new URL(request.url, 'http://unknown.invalid');
    return { host: url.host, path: normalizePath(url.pathname) };
  } catch {
    return { host: '', path: normalizePath(request.url.split('?')[0]) };
  }
}

export function grouping(event: ReportEvent): { fingerprint: string; title: string; culprit: string } {
  if (event.kind === 'request' && event.request) {
    const { method, status } = event.request;
    const { host, path } = requestParts(event.request);
    return {
      fingerprint: `${method} ${host}${path} ${status}`,
      title: `${method} ${path} ${status === 0 ? 'no answer' : status}`,
      culprit: event.route,
    };
  }
  const frames = appFrames(event.stack);
  const first = event.message.split('\n')[0];
  return {
    fingerprint: [event.type, ...(frames.length ? frames.slice(0, 3) : [normalizeMessage(event.message)])].join('\n'),
    title: !first ? event.type : first.startsWith(event.type) ? first : `${event.type}: ${first}`,
    culprit: frames[0] ?? event.route,
  };
}

export async function issueId(project: string, kind: string, fingerprint: string): Promise<string> {
  const text = `${project}\n${kind}\n${fingerprint}`;
  try {
    const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text));
    return Array.from(new Uint8Array(digest).slice(0, 8), (b) => b.toString(16).padStart(2, '0')).join('');
  } catch {
    // No crypto.subtle on a plain http page: FNV-1a, stable within the demo.
    let a = 0x811c9dc5;
    let b = 0x1000193;
    for (let i = 0; i < text.length; i++) {
      a = Math.imul(a ^ text.charCodeAt(i), 16777619);
      b = Math.imul(b ^ text.charCodeAt(text.length - 1 - i), 16777619);
    }
    return [a, b].map((n) => (n >>> 0).toString(16).padStart(8, '0')).join('');
  }
}

// ---------------------------------------------------------------------------
// Reading a posted report. Long values are cut, not refused.

const isObj = (v: unknown): v is Record<string, unknown> => v !== null && typeof v === 'object' && !Array.isArray(v);
const cut = (v: unknown, max: number): string => (typeof v === 'string' ? v.slice(0, max) : '');
const num = (v: unknown, fallback = 0): number => (typeof v === 'number' && Number.isFinite(v) ? v : fallback);

function readEvent(raw: unknown, now: number): ReportEvent | null {
  if (!isObj(raw)) return null;
  const kind = raw.kind;
  const id = cut(raw.id, 200);
  if (!id || (kind !== 'error' && kind !== 'request')) return null;
  const r = isObj(raw.request) ? raw.request : null;
  if (kind === 'request' && (!r || !cut(r.method, 200) || !cut(r.url, 2000))) return null;
  const time = num(raw.time, now);
  return {
    id,
    // A device clock can be off; nothing is kept from the future.
    time: time > 0 && time <= now ? time : now,
    count: Math.max(1, Math.min(1_000_000, Math.floor(num(raw.count, 1)))),
    kind,
    source: cut(raw.source, 200),
    type: cut(raw.type, 200) || (kind === 'request' ? 'Request' : 'Error'),
    message: cut(raw.message, 4000),
    stack: cut(raw.stack, 32000),
    route: cut(raw.route, 500),
    ...(kind === 'request' && r
      ? {
          request: {
            method: cut(r.method, 200).toUpperCase(),
            url: cut(r.url, 2000),
            status: Math.floor(num(r.status)),
            statusText: cut(r.statusText, 200),
            durationMs: Math.floor(num(r.durationMs)),
          },
        }
      : {}),
    crumbs: (Array.isArray(raw.crumbs) ? raw.crumbs.slice(-50) : []).filter(isObj).map((c) => ({
      time: num(c.time),
      kind: cut(c.kind, 200),
      level: cut(c.level, 200),
      text: cut(c.text, 500),
    })),
    ...(isObj(raw.tags)
      ? {
          tags: Object.fromEntries(
            Object.entries(raw.tags)
              .slice(0, 20)
              .filter(([k, v]) => k.trim() && typeof v === 'string' && v.trim())
              .map(([k, v]) => [cut(k.trim(), 64), cut(String(v).trim(), 200)]),
          ),
        }
      : {}),
  };
}

// ---------------------------------------------------------------------------
// Storage

function save(store: ReportStore): void {
  for (let keep = MAX_EVENTS_PER_ISSUE; keep >= 1; keep = Math.floor(keep / 2)) {
    for (const issue of store.issues) issue.events = issue.events.slice(0, keep);
    try {
      localStorage.setItem(REPORTS_KEY, JSON.stringify(store));
      return;
    } catch {
      /* quota: try again with fewer full events */
    }
  }
}

function prune(store: ReportStore, now: number): void {
  const from = now - KEEP_MS;
  for (const issue of store.issues) {
    issue.hits = issue.hits
      .filter((h) => h.t >= from)
      .sort((a, b) => a.t - b.t)
      .slice(-MAX_HITS_PER_ISSUE);
    issue.events = issue.events
      .filter((e) => e.time >= from)
      .sort((a, b) => b.time - a.time)
      .slice(0, MAX_EVENTS_PER_ISSUE);
  }
  store.issues = store.issues
    .filter((i) => i.hits.length)
    .sort((a, b) => b.lastSeen - a.lastSeen)
    .slice(0, MAX_ISSUES);
  let total = store.issues.reduce((n, i) => n + i.events.length, 0);
  // The oldest issues give up their full events first.
  for (let i = store.issues.length - 1; i >= 0 && total > MAX_EVENTS; i--) {
    total -= Math.max(0, store.issues[i].events.length - 1);
    store.issues[i].events = store.issues[i].events.slice(0, 1);
  }
}

/** Samples stay recent for a visitor who comes back later. */
function shiftSamples(store: ReportStore, delta: number): void {
  for (const issue of store.issues) {
    if (!issue.sample) continue;
    issue.firstSeen += delta;
    issue.lastSeen += delta;
    for (const hit of issue.hits) hit.t += delta;
    for (const event of issue.events) {
      event.time += delta;
      for (const crumb of event.crumbs) crumb.time += delta;
    }
  }
}

async function load(now: number): Promise<ReportStore> {
  let store: ReportStore | null = null;
  try {
    const parsed = JSON.parse(localStorage.getItem(REPORTS_KEY) ?? 'null') as ReportStore | null;
    if (parsed && Array.isArray(parsed.issues) && Array.isArray(parsed.seen)) store = parsed;
  } catch {
    /* unreadable: start again */
  }
  if (!store) {
    store = { seededAt: now, issues: await sampleIssues(now), seen: [] };
    save(store);
  } else if (now - store.seededAt > HOUR) {
    shiftSamples(store, now - store.seededAt);
    store.seededAt = now;
    save(store);
  }
  prune(store, now);
  return store;
}

async function record(store: ReportStore, stored: StoredEvent): Promise<void> {
  if (store.seen.includes(stored.id)) return;
  store.seen = [...store.seen, stored.id].slice(-MAX_SEEN);
  const g = grouping(stored);
  const id = await issueId(stored.project, stored.kind, g.fingerprint);
  let issue = store.issues.find((i) => i.id === id);
  if (!issue) {
    issue = {
      id,
      project: stored.project,
      kind: stored.kind,
      title: g.title,
      culprit: g.culprit,
      message: stored.message,
      status: 'open',
      regressed: false,
      firstSeen: stored.time,
      lastSeen: stored.time,
      lastVersion: stored.app.version,
      hits: [],
      events: [],
    };
    store.issues.push(issue);
  } else if (issue.status === 'resolved') {
    issue.status = 'open';
    issue.regressed = true;
  }
  issue.firstSeen = Math.min(issue.firstSeen, stored.time);
  if (stored.time >= issue.lastSeen) {
    issue.lastSeen = stored.time;
    issue.lastVersion = stored.app.version;
    issue.message = stored.message;
  }
  issue.hits.push({
    t: stored.time,
    n: stored.count,
    v: stored.app.version,
    os: stored.device.os,
    dn: stored.device.name,
    d: stored.device.id,
  });
  issue.events.unshift(stored);
}

// ---------------------------------------------------------------------------
// Ingest

let posts: number[] = [];

const ok = (data: unknown): ReportResult => ({ status: 200, body: { code: 'success', data, success: true, message: '' } });
const fail = (status: number, code: string, message: string): ReportResult => ({
  status,
  body: { code, data: null, success: false, message },
});

const effective = (flags: ReportFlags, project: string): ReportSettings => {
  const over = flags.projects[project];
  return {
    errors: over?.errors ?? flags.global.errors,
    requests: over?.requests ?? flags.global.requests,
    breadcrumbs: over?.breadcrumbs ?? flags.global.breadcrumbs,
  };
};

async function ingest(text: string, flags: ReportFlags, now: number): Promise<ReportResult> {
  posts = posts.filter((t) => now - t < 60_000);
  if (posts.length >= POSTS_PER_MINUTE) return fail(429, 'TOO_MANY_REQUESTS', 'Too many reports, try again in a minute');
  posts.push(now);
  const tooLarge = () => fail(413, 'REPORT_TOO_LARGE', 'At most 256 KB and 20 events in one report');
  if (new TextEncoder().encode(text).length > MAX_BODY_BYTES) return tooLarge();
  const invalid = () => fail(400, 'INVALID_REPORT', 'The report is not valid');
  let body: unknown;
  try {
    body = JSON.parse(text);
  } catch {
    return invalid();
  }
  if (!isObj(body) || body.v !== 1 || !Array.isArray(body.events) || !body.events.length) return invalid();
  if (body.events.length > MAX_EVENTS_PER_POST) return tooLarge();
  const device = isObj(body.device) ? body.device : {};
  const deviceId = cut(device.id, 200);
  const events = body.events.map((e) => readEvent(e, now));
  if (!deviceId || events.some((e) => !e)) return invalid();

  const project = cut(body.project, 200) || 'default';
  const settings = effective(flags, project);
  const wanted = (events as ReportEvent[]).filter((e) =>
    e.kind === 'error' ? settings.errors === true : settings.requests === true,
  );
  if (!wanted.length) return fail(403, 'REPORTS_OFF', 'Reports are switched off for this project');

  const app = isObj(body.app) ? body.app : {};
  const sdk = isObj(body.sdk) ? body.sdk : {};
  const user = cut(body.user, 200);
  const store = await load(now);
  for (const event of wanted) {
    await record(store, {
      ...event,
      project,
      app: { name: cut(app.name, 200), version: cut(app.version, 200), build: cut(app.build, 200) },
      device: { id: deviceId, name: cut(device.name, 200), os: cut(device.os, 200), osVersion: cut(device.osVersion, 200) },
      ...(user ? { user } : {}),
      sdk: { name: cut(sdk.name, 200), version: cut(sdk.version, 200) },
    });
  }
  prune(store, now);
  save(store);
  return ok({ accepted: wanted.length, dropped: events.length - wanted.length });
}

// ---------------------------------------------------------------------------
// The panel's views

const total = (hits: Hit[]): number => hits.reduce((n, h) => n + h.n, 0);
const devicesOf = (hits: Hit[]): number => new Set(hits.map((h) => h.d)).size;
const between = (hits: Hit[], from: number, to: number): Hit[] => hits.filter((h) => h.t >= from && h.t <= to);

function tally(hits: Hit[], key: (h: Hit) => string): { name: string; count: number }[] {
  const counts = new Map<string, number>();
  for (const h of hits) {
    const name = key(h);
    if (name) counts.set(name, (counts.get(name) ?? 0) + h.n);
  }
  return Array.from(counts, ([name, count]) => ({ name, count })).sort((a, b) => b.count - a.count);
}

function span(url: URL, now: number): { range: string; from: number; to: number; bucketMs: number; buckets: number } {
  const asked = url.searchParams.get('range') ?? '';
  const range = asked in RANGES ? asked : '7d';
  const { ms, bucketMs } = RANGES[range];
  const buckets = ms / bucketMs;
  // Whole buckets, the last one still filling.
  const from = (Math.floor(now / bucketMs) - buckets + 1) * bucketMs;
  return { range, from, to: now, bucketMs, buckets };
}

function issueView(issue: StoredIssue, from: number, to: number) {
  const hits = between(issue.hits, from, to);
  const spark = new Array<number>(24).fill(0);
  const width = (to - from) / 24 || 1;
  for (const h of hits) spark[Math.min(23, Math.floor((h.t - from) / width))] += h.n;
  return {
    id: issue.id,
    project: issue.project,
    kind: issue.kind,
    title: issue.title,
    culprit: issue.culprit,
    message: issue.message,
    status: issue.status,
    regressed: issue.regressed,
    firstSeen: issue.firstSeen,
    lastSeen: issue.lastSeen,
    count: total(hits),
    devices: devicesOf(hits),
    lastVersion: issue.lastVersion,
    ...(issue.resolvedVersion ? { resolvedVersion: issue.resolvedVersion } : {}),
    spark,
    ...(issue.sample ? { sample: true } : {}),
  };
}

function tokenizeQuery(raw: string): string[] {
  const tokens: string[] = [];
  let cur = '';
  let inQuote = false;
  for (const ch of raw) {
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
}

function parseListFilters(url: URL) {
  const param = (name: string) => url.searchParams.get(name) ?? '';
  let status = param('status') || 'open';
  let kind = param('kind');
  let project = param('project');
  let version = param('version');
  let os = param('os');
  let user = param('user');
  let tag = param('tag');
  let regressed = param('regressed') === 'true' || param('regressed') === '1';
  const free: string[] = [];
  for (const tok of tokenizeQuery((param('q') ?? '').trim())) {
    const idx = tok.indexOf(':');
    if (idx <= 0 || idx === tok.length - 1) {
      free.push(tok);
      continue;
    }
    const k = tok.slice(0, idx).toLowerCase();
    const v = tok.slice(idx + 1);
    if (k === 'user') {
      if (!user) user = v;
    } else if (k === 'tag') {
      if (!tag) tag = v;
    } else if (k === 'os') {
      if (!os) os = v;
    } else if (k === 'version' || k === 'release') {
      if (!version) version = v;
    } else if (k === 'project') {
      if (!project) project = v;
    } else if (k === 'kind' && (v === 'error' || v === 'request')) {
      if (!kind) kind = v;
    } else if (k === 'is') {
      const lv = v.toLowerCase();
      if (lv === 'regressed') regressed = true;
      else if (lv === 'open' || lv === 'resolved' || lv === 'ignored') status = lv;
      else free.push(tok);
    } else free.push(tok);
  }
  return {
    status,
    kind,
    project,
    version,
    os,
    user,
    tag,
    regressed,
    q: free.join(' ').toLowerCase(),
    sort: param('sort') || 'last',
    offset: Math.max(0, Math.floor(Number(param('offset')) || 0)),
    limit: Math.min(200, Math.max(1, Math.floor(Number(param('limit')) || 50))),
  };
}

function issueTags(issue: StoredIssue): Record<string, { name: string; count: number }[]> {
  const map = new Map<string, Map<string, number>>();
  for (const ev of issue.events) {
    if (!ev.tags) continue;
    for (const [k, v] of Object.entries(ev.tags)) {
      let values = map.get(k);
      if (!values) {
        values = new Map<string, number>();
        map.set(k, values);
      }
      values.set(v, (values.get(v) ?? 0) + ev.count);
    }
  }
  const out: Record<string, { name: string; count: number }[]> = {};
  for (const [k, values] of map) {
    out[k] = Array.from(values, ([name, count]) => ({ name, count }))
      .sort((a, b) => b.count - a.count)
      .slice(0, 10);
  }
  return out;
}

function releases(store: ReportStore, url: URL, now: number): ReportResult {
  const { range, from, to } = span(url, now);
  const project = url.searchParams.get('project') ?? '';
  const issues = store.issues.filter((i) => !project || i.project === project);
  const step = (to - from) / 14 || HOUR;
  const byVersion = new Map<
    string,
    {
      version: string;
      events: number;
      devices: Set<string>;
      issues: Set<string>;
      openIssues: Set<string>;
      newIssues: Set<string>;
      regressedIssues: Set<string>;
      firstSeen: number;
      lastSeen: number;
      spark: number[];
    }
  >();
  for (const issue of issues) {
    const firstVer = issue.hits[0]?.v ?? '';
    for (const h of between(issue.hits, from, to)) {
      if (!h.v) continue;
      let entry = byVersion.get(h.v);
      if (!entry) {
        entry = {
          version: h.v,
          events: 0,
          devices: new Set(),
          issues: new Set(),
          openIssues: new Set(),
          newIssues: new Set(),
          regressedIssues: new Set(),
          firstSeen: h.t,
          lastSeen: h.t,
          spark: new Array<number>(14).fill(0),
        };
        byVersion.set(h.v, entry);
      }
      entry.events += h.n;
      if (h.d) entry.devices.add(h.d);
      entry.issues.add(issue.id);
      if (issue.status === 'open') entry.openIssues.add(issue.id);
      if (firstVer === h.v) entry.newIssues.add(issue.id);
      if (issue.regressed) entry.regressedIssues.add(issue.id);
      entry.firstSeen = Math.min(entry.firstSeen, h.t);
      entry.lastSeen = Math.max(entry.lastSeen, h.t);
      const slot = Math.min(13, Math.max(0, Math.floor((h.t - from) / step)));
      entry.spark[slot] += h.n;
    }
  }
  const listOut = Array.from(byVersion.values())
    .map((e) => ({
      version: e.version,
      events: e.events,
      devices: e.devices.size,
      issues: e.issues.size,
      openIssues: e.openIssues.size,
      newIssues: e.newIssues.size,
      regressedIssues: e.regressedIssues.size,
      firstSeen: e.firstSeen,
      lastSeen: e.lastSeen,
      spark: e.spark,
    }))
    .sort((a, b) => b.lastSeen - a.lastSeen || b.events - a.events);
  return ok({ range, project, releases: listOut });
}

function summary(store: ReportStore, url: URL, flags: ReportFlags, now: number): ReportResult {
  const { range, from, to, bucketMs, buckets } = span(url, now);
  const project = url.searchParams.get('project') ?? '';
  const issues = store.issues.filter((i) => !project || i.project === project);
  const hits = issues.flatMap((i) => between(i.hits, from, to));
  const before = from - buckets * bucketMs;
  const previousHits = issues.flatMap((i) => i.hits.filter((h) => h.t >= before && h.t < from));
  const series = Array.from({ length: buckets }, (_, i) => ({ t: from + i * bucketMs, errors: 0, requests: 0 }));
  for (const issue of issues) {
    for (const h of between(issue.hits, from, to)) {
      const bucket = series[Math.min(buckets - 1, Math.floor((h.t - from) / bucketMs))];
      bucket[issue.kind === 'error' ? 'errors' : 'requests'] += h.n;
    }
  }
  const views = project
    ? [effective(flags, project)]
    : [flags.global, ...Object.keys(flags.projects).map((name) => effective(flags, name))];
  return ok({
    enabled: { errors: views.some((s) => s.errors === true), requests: views.some((s) => s.requests === true) },
    range,
    from,
    to,
    bucketMs,
    totals: {
      events: total(hits),
      newIssues: issues.filter((i) => i.firstSeen >= from).length,
      openIssues: issues.filter((i) => i.status === 'open').length,
      devices: devicesOf(hits),
    },
    previous: {
      events: total(previousHits),
      newIssues: issues.filter((i) => i.firstSeen >= before && i.firstSeen < from).length,
      devices: devicesOf(previousHits),
    },
    series,
    topIssues: issues
      .filter((i) => i.status === 'open')
      .map((i) => issueView(i, from, to))
      .filter((i) => i.count > 0)
      .sort((a, b) => b.count - a.count)
      .slice(0, 6),
    versions: tally(hits, (h) => h.v).slice(0, 6),
    systems: tally(hits, (h) => h.os).slice(0, 6),
    projects: Array.from(new Set(store.issues.map((i) => i.project))).sort(),
  });
}

function list(store: ReportStore, url: URL, now: number): ReportResult {
  const { from, to } = span(new URL(`?range=${url.searchParams.get('range') ?? '30d'}`, url), now);
  const f = parseListFilters(url);
  const [tagKey, tagVal = ''] = f.tag ? f.tag.split(':') : ['', ''];
  const matching = store.issues
    .filter((i) => {
      const hits = between(i.hits, from, to);
      return (
        hits.length > 0 &&
        (!f.project || i.project === f.project) &&
        (!f.kind || i.kind === f.kind) &&
        (!f.version || hits.some((h) => h.v === f.version)) &&
        (!f.os || hits.some((h) => h.os.toLowerCase() === f.os.toLowerCase())) &&
        (!f.regressed || i.regressed) &&
        (!f.user || i.events.some((e) => e.user === f.user)) &&
        (!tagKey || i.events.some((e) => e.tags && tagKey in e.tags && (!tagVal || e.tags[tagKey] === tagVal))) &&
        (!f.q || `${i.title}\n${i.culprit}\n${i.message}`.toLowerCase().includes(f.q))
      );
    })
    .map((i) => issueView(i, from, to));
  const of = (s: Status) => matching.filter((i) => i.status === s).length;
  const key = f.sort === 'first' ? 'firstSeen' : f.sort === 'count' ? 'count' : f.sort === 'devices' ? 'devices' : 'lastSeen';
  const items = matching.filter((i) => f.status === 'all' || i.status === f.status).sort((a, b) => b[key] - a[key]);
  return ok({
    total: items.length,
    counts: { open: of('open'), resolved: of('resolved'), ignored: of('ignored') },
    items: items.slice(f.offset, f.offset + f.limit),
  });
}

function detail(issue: StoredIssue, url: URL, now: number): ReportResult {
  const { from, to, bucketMs, buckets } = span(url, now);
  const hits = between(issue.hits, from, to);
  const series = Array.from({ length: buckets }, (_, i) => ({ t: from + i * bucketMs, count: 0 }));
  for (const h of hits) series[Math.min(buckets - 1, Math.floor((h.t - from) / bucketMs))].count += h.n;
  const tags = issueTags(issue);
  return ok({
    issue: issueView(issue, from, to),
    series,
    versions: tally(hits, (h) => h.v),
    systems: tally(hits, (h) => h.os),
    deviceNames: tally(hits, (h) => h.dn),
    ...(Object.keys(tags).length ? { tags } : {}),
    events: issue.events.slice(0, 50).map((e) => ({
      id: e.id,
      time: e.time,
      count: e.count,
      version: e.app.version,
      os: e.device.os,
      device: e.device.name,
      deviceId: e.device.id,
      ...(e.user ? { user: e.user } : {}),
    })),
    firstVersion: issue.hits[0]?.v ?? '',
    latest: issue.events[0] ?? null,
  });
}

/** Answers everything under `/reports/`; `endpoint` is the path after `/api/v1`. */
export async function handleReports(
  method: string,
  endpoint: string,
  url: URL,
  readBody: () => Promise<string>,
  flags: ReportFlags,
  now = Date.now(),
): Promise<ReportResult> {
  const notFound = () => fail(404, 'ISSUE_NOT_FOUND', 'The issue was not found');
  if (method === 'POST' && endpoint === '/reports/events') return ingest(await readBody(), flags, now);

  const store = await load(now);
  if (method === 'GET' && endpoint === '/reports/summary') return summary(store, url, flags, now);
  if (method === 'GET' && endpoint === '/reports/releases') return releases(store, url, now);
  if (method === 'GET' && endpoint === '/reports/issues') return list(store, url, now);

  if (method === 'POST' && endpoint === '/reports/issues/merge') {
    let body: unknown;
    try {
      body = JSON.parse(await readBody());
    } catch {
      body = null;
    }
    const primaryId = isObj(body) && typeof body.primaryId === 'string' ? body.primaryId : '';
    const mergeIds = isObj(body) && Array.isArray(body.mergeIds) ? body.mergeIds.filter((x): x is string => typeof x === 'string') : [];
    const primary = store.issues.find((i) => i.id === primaryId);
    if (!primary) return notFound();
    const targets = store.issues.filter((i) => i.id !== primaryId && mergeIds.includes(i.id));
    for (const other of targets) {
      primary.hits.push(...other.hits);
      primary.events.push(...other.events);
      primary.firstSeen = Math.min(primary.firstSeen, other.firstSeen);
      if (other.lastSeen > primary.lastSeen) {
        primary.lastSeen = other.lastSeen;
        primary.lastVersion = other.lastVersion;
      }
    }
    primary.hits.sort((a, b) => a.t - b.t);
    primary.events.sort((a, b) => b.time - a.time);
    store.issues = store.issues.filter((i) => !targets.includes(i));
    save(store);
    return ok({ primaryId, merged: targets.length });
  }

  const one = endpoint.match(/^\/reports\/issues\/([^/]+)(?:\/events\/([^/]+))?$/);
  if (method === 'GET' && one) {
    const issue = store.issues.find((i) => i.id === one[1]);
    if (!issue) return notFound();
    if (!one[2]) return detail(issue, url, now);
    const event = issue.events.find((e) => e.id === decodeURIComponent(one[2]));
    return event ? ok(event) : fail(404, 'ISSUE_NOT_FOUND', 'The event was not found');
  }

  const changesStatus = method === 'POST' && endpoint === '/reports/issues/status';
  if (changesStatus || (method === 'DELETE' && endpoint === '/reports/issues')) {
    let body: unknown;
    try {
      body = JSON.parse(await readBody());
    } catch {
      body = null;
    }
    const ids = isObj(body) && Array.isArray(body.ids) ? body.ids : null;
    const status = isObj(body) ? body.status : null;
    const resolvedVersion = isObj(body) && typeof body.resolvedVersion === 'string' ? body.resolvedVersion : '';
    if (!ids || !ids.length || ids.length > 200 || (changesStatus && !['open', 'resolved', 'ignored'].includes(status as string))) {
      return fail(400, 'error', 'ids (1 to 200) and, for a status change, a valid status are required');
    }
    const picked = store.issues.filter((i) => ids.includes(i.id));
    if (!picked.length) return notFound();
    if (changesStatus) {
      for (const issue of picked) {
        issue.status = status as Status;
        issue.regressed = false;
        if (status === 'resolved' && resolvedVersion) {
          issue.resolvedVersion = resolvedVersion === 'current' ? issue.lastVersion : resolvedVersion;
        } else {
          delete issue.resolvedVersion;
        }
      }
    } else {
      store.issues = store.issues.filter((i) => !picked.includes(i));
    }
    save(store);
    return ok(changesStatus ? { changed: picked.length } : { deleted: picked.length });
  }

  return fail(404, 'error', 'Not Found');
}

// ---------------------------------------------------------------------------
// Sample issues of a made-up shop app. Times are counted back from now.

/** 2.4.1 came out this many days ago. */
const RELEASE_DAYS = 6;
const OLD = '2.3.0';
const NEW = '2.4.1';

const SAMPLE_DEVICES: [string, string, string][] = [
  ['Pixel 9', 'Android', '16'],
  ['Galaxy S24', 'Android', '15'],
  ['Galaxy A55', 'Android', '15'],
  ['iPhone 15', 'iOS', '18.5'],
  ['iPhone 13 mini', 'iOS', '18.5'],
  ['iPad Air', 'iPadOS', '18.5'],
  ['Redmi Note 13', 'Android', '14'],
];

interface Sample {
  kind: Kind;
  type: string;
  message: string;
  source: string;
  route: string;
  /** Innermost first: `function|file in package:shop|line`. */
  frames?: string[];
  request?: [method: string, path: string, status: number, statusText: string, durationMs: number];
  /** Log lines and screens before it, oldest first: `kind|level|text`. */
  steps: string[];
  status?: Status;
  regressed?: boolean;
  /** First and last day, in days ago. */
  days: [number, number];
  /** Occurrences a day with the old and with the new version. */
  rate: [number, number];
}

const SAMPLES: Sample[] = [
  {
    kind: 'error', type: 'StateError', source: 'flutterError', route: '/cart',
    message: 'Bad state: cart was restored without a currency',
    frames: ['CartStore.total|cart/cart_store.dart|88', 'CartSummary.build|cart/cart_summary.dart|34'],
    steps: ['route|info|push /', 'log|info|Session restored', 'route|info|push /cart', 'log|warn|Saved cart is from an older version'],
    days: [6, 0], rate: [0, 11],
  },
  {
    kind: 'request', type: 'DioException', source: 'api', route: '/checkout',
    message: 'The order service is not available',
    request: ['POST', '/v2/orders', 503, 'Service Unavailable', 8120],
    steps: ['route|info|push /checkout', 'log|info|Payment method selected', 'request|info|GET /v2/shipping 200', 'log|info|Placing order'],
    days: [27, 0], rate: [0.5, 9],
  },
  {
    kind: 'error', type: 'TypeError', source: 'flutterError', route: '/checkout/address',
    message: 'Null check operator used on a null value',
    frames: ['AddressForm._submit|checkout/address_form.dart|142', 'PrimaryButton._onTap|widgets/primary_button.dart|51'],
    steps: ['route|info|push /checkout', 'route|info|push /checkout/address', 'log|info|Postal code left empty'],
    days: [6, 0], rate: [0, 6],
  },
  {
    kind: 'request', type: 'DioException', source: 'api', route: '/product',
    message: 'Connection timed out',
    request: ['GET', '/v2/products/48213', 0, '', 30000],
    steps: ['route|info|push /search', 'log|info|Searched for "lamp"', 'route|info|push /product'],
    days: [29, 0], rate: [3, 3],
  },
  {
    kind: 'error', type: 'RangeError', source: 'uncaughtError', route: '/product',
    message: 'RangeError (index): Invalid value: Not in inclusive range 0..2: 3',
    frames: ['GalleryController.show|product/gallery_controller.dart|57', 'ProductGallery._onSwipe|product/product_gallery.dart|93'],
    steps: ['route|info|push /product', 'log|info|Gallery loaded with 3 photos'],
    days: [24, 0], rate: [2, 2],
  },
  {
    kind: 'error', type: 'FormatException', source: 'uncaughtError', route: '/cart',
    message: 'FormatException: Invalid double "1.299,00"',
    frames: ['parsePrice|util/price.dart|19', 'CartStore.applyOffer|cart/cart_store.dart|131'],
    steps: ['route|info|push /cart', 'log|info|Offer SPRING applied'],
    regressed: true, days: [21, 0], rate: [1, 3],
  },
  {
    kind: 'request', type: 'HttpException', source: 'api', route: '/cart',
    message: 'Internal Server Error',
    request: ['POST', '/v2/coupons/apply', 500, 'Internal Server Error', 640],
    steps: ['route|info|push /cart', 'log|info|Coupon entered'],
    days: [14, 0], rate: [1, 2],
  },
  {
    kind: 'error', type: 'FlutterError', source: 'flutterError', route: '/orders',
    message: 'A RenderFlex overflowed by 42 pixels on the right.',
    frames: ['OrderRow.build|orders/order_row.dart|27'],
    steps: ['route|info|push /orders'],
    status: 'ignored', days: [28, 0], rate: [2, 2],
  },
  {
    kind: 'error', type: 'PlatformException', source: 'uncaughtError', route: '/product',
    message: 'PlatformException(error, Share sheet unavailable, null, null)',
    frames: ['ShareService.share|services/share_service.dart|22'],
    steps: ['route|info|push /product', 'log|info|Share tapped'],
    status: 'resolved', days: [26, 9], rate: [1, 1],
  },
  {
    kind: 'request', type: 'DioException', source: 'api', route: '/orders',
    message: 'Bad Gateway',
    request: ['GET', '/v2/orders/90211', 502, 'Bad Gateway', 1210],
    steps: ['route|info|push /orders', 'log|info|Opened an order'],
    status: 'resolved', days: [19, 11], rate: [3, 0],
  },
  {
    kind: 'error', type: 'TimeoutException', source: 'talker', route: '/review',
    message: 'TimeoutException after 0:00:20.000000: Photo upload did not finish',
    frames: ['ReviewUploader.upload|review/review_uploader.dart|64'],
    steps: ['route|info|push /review', 'log|info|Photo picked, 4.1 MB', 'log|warn|Upload is slow'],
    days: [12, 0], rate: [1, 1],
  },
  {
    kind: 'error', type: 'LateInitializationError', source: 'uncaughtError', route: '/wishlist',
    message: "LateInitializationError: Field 'items' has not been initialized.",
    frames: ['WishlistPage._refresh|wishlist/wishlist_page.dart|45'],
    steps: ['route|info|push /wishlist', 'log|info|Pulled to refresh'],
    status: 'resolved', days: [29, 8], rate: [2, 0],
  },
];

/** Stack lines as Dart prints them: the app's frames, then the framework's. */
function sampleStack(frames: string[] = []): string {
  if (!frames.length) return '';
  const lines = frames.map((f) => {
    const [fn, file, line] = f.split('|');
    return `${fn} (package:shop/${file}:${line}:7)`;
  });
  lines.push(
    'GestureRecognizer.invokeCallback (package:flutter/src/gestures/recognizer.dart:345:24)',
    'TapGestureRecognizer.handleTapUp (package:flutter/src/gestures/tap.dart:652:11)',
    '_rootRunUnary (dart:async/zone.dart:1538:47)',
  );
  return lines.map((line, i) => `#${i}      ${line}`).join('\n');
}

export async function sampleIssues(now: number): Promise<StoredIssue[]> {
  // The same numbers on every visit.
  let seed = 7;
  const random = () => (seed = (seed * 48271) % 2147483647) / 2147483647;
  const issues: StoredIssue[] = [];
  for (const [index, s] of SAMPLES.entries()) {
    const request = s.request
      ? { method: s.request[0], url: `https://api.example.com${s.request[1]}`, status: s.request[2], statusText: s.request[3], durationMs: s.request[4] }
      : undefined;
    const base = {
      kind: s.kind,
      source: s.source,
      type: s.type,
      message: s.message,
      stack: sampleStack(s.frames),
      route: s.route,
      ...(request ? { request } : {}),
    };
    const hits: (Hit & { device: Device })[] = [];
    for (let day = s.days[0]; day >= s.days[1]; day--) {
      const released = day <= RELEASE_DAYS;
      const rate = s.rate[released ? 1 : 0];
      if (!rate) continue;
      const count = Math.max(1, Math.round(rate * (0.6 + random() * 0.8)));
      // A few devices a day, each with its share.
      const parts = Math.min(count, 1 + Math.floor(random() * 3));
      for (let p = 0; p < parts; p++) {
        const pick = Math.floor(random() * SAMPLE_DEVICES.length);
        const [name, os, osVersion] = SAMPLE_DEVICES[pick];
        // Each name stands for a few different phones.
        const unit = Math.floor(random() * 4);
        hits.push({
          t: Math.round(now - day * DAY - random() * 20 * HOUR - 60_000),
          n: p === 0 ? count - (parts - 1) : 1,
          v: released && (s.days[0] <= RELEASE_DAYS || random() < 0.85) ? NEW : OLD,
          os,
          dn: name,
          d: `sample-${pick}-${unit}.local`,
          device: { id: `sample-${pick}-${unit}.local`, name, os, osVersion },
        });
      }
    }
    hits.sort((a, b) => a.t - b.t);
    const events: StoredEvent[] = hits
      .slice(-4)
      .reverse()
      .map((hit, i) => ({
        ...base,
        id: `sample-${index}-${i}`,
        time: hit.t,
        count: hit.n,
        crumbs: [...s.steps, request ? `request|error|${request.method} ${s.request![1]} ${request.status || 'no answer'}` : `error|error|${s.type}`].map(
          (step, at, all) => {
            const [kind, level, text] = step.split('|');
            return { time: hit.t - (all.length - 1 - at) * 2300, kind, level, text };
          },
        ),
        project: 'default',
        app: { name: 'Shop', version: hit.v, build: hit.v === NEW ? '87' : '80' },
        device: hit.device,
        user: `demo-${1000 + Math.floor(random() * 90)}`,
        sdk: { name: 'logspy-flutter', version: '1.4.0' },
        tags: {
          env: 'production',
          feature: s.route.split('/').filter(Boolean)[0] || 'home',
          tier: random() < 0.35 ? 'pro' : 'standard',
        },
      }));
    const g = grouping(events[0]);
    issues.push({
      id: await issueId('default', s.kind, g.fingerprint),
      project: 'default',
      kind: s.kind,
      title: g.title,
      culprit: g.culprit,
      message: s.message,
      status: s.status ?? 'open',
      regressed: s.regressed ?? false,
      firstSeen: hits[0].t,
      lastSeen: hits[hits.length - 1].t,
      lastVersion: hits[hits.length - 1].v,
      sample: true,
      hits: hits.map(({ device: _device, ...hit }) => hit),
      events,
    });
  }
  return issues;
}
