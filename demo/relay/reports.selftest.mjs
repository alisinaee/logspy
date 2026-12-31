// Checks the demo relay's grouping and summary numbers:
//   node --experimental-strip-types relay/reports.selftest.mjs
import assert from 'node:assert/strict';

const saved = new Map();
globalThis.localStorage = { getItem: (k) => saved.get(k) ?? null, setItem: (k, v) => saved.set(k, String(v)) };
const { handleReports, grouping, issueId, sampleIssues, REPORTS_KEY } = await import('./reports.ts');

const now = Date.UTC(2026, 5, 15, 12, 30);
const on = { global: { errors: true, requests: true, breadcrumbs: null }, projects: {} };
const call = async (method, path, body, flags = on) => {
  const url = new URL(`http://x/api/v1${path}`);
  return handleReports(method, url.pathname.slice('/api/v1'.length), url, async () => JSON.stringify(body), flags, now);
};
const get = async (path) => (await call('GET', path)).body.data;

// Grouping: line numbers, framework frames and ids do not make a new issue.
const error = (stack, message = 'x') => grouping({ kind: 'error', type: 'StateError', message, stack, route: '/c' });
const a = error('#0      Cart.total (package:shop/cart.dart:1:2)\n#1      f (package:flutter/a.dart:3:4)');
const b = error('#0      Cart.total (package:shop/cart.dart:9:9)');
assert.equal(a.fingerprint, b.fingerprint);
assert.equal(a.culprit, 'Cart.total (package:shop/cart.dart)');
assert.equal(error('', 'Order 12 "a" failed').fingerprint, error('', 'Order 99 "b" failed').fingerprint);
const req = (path, status) => grouping({ kind: 'request', route: '', request: { method: 'POST', url: `https://api.example.com${path}`, status } });
assert.equal(req('/orders/12?x=1', 503).title, 'POST /orders/:id 503');
assert.equal(req('/orders/0b5f1c2a9d', 503).fingerprint, req('/orders/7', 503).fingerprint);
assert.equal(req('/orders/7', 0).title, 'POST /orders/:id no answer');
assert.match(await issueId('p', 'error', 'f'), /^[0-9a-f]{16}$/);

// Samples.
const samples = await sampleIssues(now);
assert.equal(samples.length, 12);
assert.equal(new Set(samples.map((i) => i.id)).size, 12);
assert.ok(samples.every((i) => i.sample && i.lastSeen <= now && i.firstSeen > now - 30 * 86_400_000));

// Summary numbers agree with each other.
for (const range of ['24h', '7d', '30d']) {
  const s = await get(`/reports/summary?range=${range}`);
  assert.equal(s.series.length, { '24h': 24, '7d': 28, '30d': 30 }[range]);
  assert.equal(s.series.reduce((n, p) => n + p.errors + p.requests, 0), s.totals.events);
  assert.equal(s.versions.reduce((n, v) => n + v.count, 0), s.totals.events);
  const all = await get(`/reports/issues?status=all&range=${range}`);
  assert.equal(all.items.reduce((n, i) => n + i.count, 0), s.totals.events);
  assert.ok(all.items.every((i) => i.spark.reduce((x, y) => x + y) === i.count));
}
const week = await get('/reports/summary?range=7d');
assert.ok(week.totals.events > week.previous.events * 1.5, 'the newer version shows a jump');

// Ingest: counts once, comes back, refused when off.
const report = (id) => ({
  v: 1,
  project: 'default',
  device: { id: 'room.local', name: 'Pixel 9', os: 'Android' },
  app: { version: '1.0.0' },
  events: [{ id, time: now, count: 3, kind: 'error', type: 'StateError', message: 'boom', stack: '' }],
});
assert.equal((await call('POST', '/reports/events', report('e1'))).body.data.accepted, 1);
await call('POST', '/reports/events', report('e1'));
const issue = (await get('/reports/issues?q=boom')).items[0];
assert.equal(issue.count, 3);
assert.equal((await call('POST', '/reports/issues/status', { ids: [issue.id], status: 'resolved' })).body.data.changed, 1);
await call('POST', '/reports/events', report('e2'));
const back = await get(`/reports/issues/${issue.id}`);
assert.deepEqual([back.issue.status, back.issue.regressed, back.issue.count], ['open', true, 6]);
assert.equal((await get(`/reports/issues/${issue.id}/events/e2`)).app.version, '1.0.0');
const off = { global: { errors: null, requests: null, breadcrumbs: null }, projects: {} };
assert.equal((await call('POST', '/reports/events', report('e3'), off)).status, 403);
assert.equal((await call('POST', '/reports/events', { v: 1 })).status, 400);

// Releases, tags, structured search, version-aware resolve, and merge.
const rels = await get('/reports/releases?range=30d');
assert.ok(rels.releases.length >= 2);
assert.equal(rels.releases.every((r) => r.spark.length === 14 && r.events > 0), true);
const tagged = await get('/reports/issues?q=tag:feature:cart&range=30d');
assert.ok(tagged.items.length >= 1);
// Tag filter works even when both ?q=tag:... and ?tag=... are sent together (as Issues page does).
const taggedBoth = await get('/reports/issues?q=tag:feature:cart&tag=feature:cart&range=30d');
assert.ok(taggedBoth.items.length >= 1);
const regressed = await get('/reports/issues?q=is:regressed&range=30d');
assert.ok(regressed.items.every((i) => i.regressed));
const withTags = await get(`/reports/issues/${tagged.items[0].id}`);
assert.ok(withTags.tags?.env?.length >= 1);
const mergeTargets = (await get('/reports/issues?status=all&range=30d')).items.filter((i) => i.sample);
assert.equal((await call('POST', '/reports/issues/merge', { primaryId: mergeTargets[0].id, mergeIds: [mergeTargets[1].id] })).body.data.merged, 1);

// A deleted sample stays deleted.
const first = (await get('/reports/issues?status=all')).items.find((i) => i.sample);
assert.equal((await call('DELETE', '/reports/issues', { ids: [first.id] })).body.data.deleted, 1);
assert.equal((await call('GET', `/reports/issues/${first.id}`)).body.code, 'ISSUE_NOT_FOUND');
console.log(`ok, ${saved.get(REPORTS_KEY).length} characters stored; 7d events ${week.totals.events} after ${week.previous.events}`);
