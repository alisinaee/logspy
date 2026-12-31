import assert from 'node:assert/strict';
import * as m from './issues-model.js';

const empty = m.readFilters(new URLSearchParams());
assert.equal(empty.status, 'open');
assert.equal(empty.range, '7d');
assert.equal(m.hasNarrowing(empty), false);
const odd = m.readFilters(
  new URLSearchParams('status=x&range=1y&sort=z&offset=-4&q=a%26b'),
);
assert.deepEqual(
  [odd.status, odd.range, odd.sort, odd.offset, odd.q],
  ['open', '7d', 'last', 0, 'a&b'],
);
const base = new URLSearchParams('offset=50&q=x&tab=1');
assert.equal(
  m.writeFilters(base, { status: 'resolved' }).toString(),
  'q=x&tab=1&status=resolved',
);
assert.equal(m.writeFilters(base, { q: '', range: '7d' }).toString(), 'tab=1');
assert.equal(m.writeFilters(base, { offset: 100 }).get('offset'), '100');

assert.equal(m.changeText(118, 100, '7d'), '↑ 18% more than the 7 days before');
assert.equal(m.changeText(1, 2, '24h'), '↓ 50% less than the 24 hours before');
assert.equal(m.changeText(4, 0, '30d'), '↑ None in the 30 days before');
assert.equal(m.changeText(0, 0, '7d'), 'Same as the 7 days before');
assert.equal(m.changeText(1000, 1001, '7d'), 'Same as the 7 days before');

const now = Date.UTC(2026, 0, 10);
assert.equal(m.relativeTime(now - 2000, now), 'now');
assert.equal(m.relativeTime(now - 5 * 60000, now), '5 minutes ago');
assert.equal(m.relativeTime(now - 3 * 3600000, now), '3 hours ago');
assert.equal(m.relativeTime(now - 86400000, now), 'yesterday');
assert.equal(m.relativeTime(now - 400 * 86400000, now), 'last year');
assert.equal(m.beforeText(900, 1000), '100 ms before');
assert.equal(m.beforeText(0, 2500), '2.5 s before');
assert.equal(m.beforeText(0, 180000), '3 min before');
assert.equal(m.isNew({ firstSeen: now - 1000 }, now), true);

const folded = m.foldStack(
  [
    '#0 pay (package:shop/pay.dart:4)',
    '#1 x (package:flutter/src/a.dart:1)',
    '#2 y (dart:async/zone.dart:2)',
    '<asynchronous suspension>',
    '',
    '#3 main (package:shop/main.dart:9)',
    '#4 z (package:logspy/src/b.dart:2)',
  ].join('\n'),
);
assert.deepEqual(
  folded.map((g) => [g.framework, g.lines.length]),
  [
    [false, 1],
    [true, 3],
    [false, 1],
    [true, 1],
  ],
);
assert.deepEqual(m.foldStack(undefined), []);

assert.equal(m.safeHttpUrl('javascript:alert(1)'), null);
assert.equal(m.safeHttpUrl('/relative'), null);
assert.equal(m.safeHttpUrl('https://a.test/x'), 'https://a.test/x');

const md = m.toMarkdown(
  {
    title: 'Bad <img> @team\n# x',
    project: 'shop',
    status: 'open',
    regressed: true,
    count: 2,
    devices: 1,
    firstSeen: now,
    lastSeen: now,
  },
  {
    time: now,
    message: 'has ``` inside',
    stack: '#0 a',
    app: { name: 'Shop', version: '2.0', build: '7' },
    crumbs: [{ time: now - 1000, kind: 'log', text: 'hi' }],
  },
);
assert.match(md, /^## Bad \\<img\\> @\u200bteam \\# x\n/);
assert.match(md, /````\nhas ``` inside\n````/);
assert.match(md, /- App: Shop 2\.0 \(7\)/);
assert.match(md, /1\.0 s before {2}log {2}hi/);
assert.match(md, /came back/);

const merged = m.keepOrder(
  [{ id: 'a', n: 1 }, { id: 'b' }, { id: 'gone' }],
  [{ id: 'new' }, { id: 'b' }, { id: 'a', n: 2 }],
);
assert.deepEqual(merged, {
  items: [{ id: 'a', n: 2 }, { id: 'b' }],
  waiting: 1,
});
assert.equal(
  m.deviceText({ name: 'Pixel 9', os: 'Android', osVersion: '16' }),
  'Pixel 9, Android 16',
);
assert.equal(m.deviceText({ os: 'iOS' }), 'iOS');
assert.equal(m.deviceText(undefined), '');
assert.equal(
  m.appText({ name: 'Shop', version: '2.4.1', build: '87' }),
  'Shop 2.4.1 (87)',
);
assert.equal(m.appText({ build: '87' }), '(87)');
{
  const q = m.filterQuery(new URLSearchParams('project=app&q=boom&secret=abc&token=t&offset=50'));
  assert.ok(q.includes('project=app') && q.includes('q=boom'), q);
  assert.ok(!q.includes('secret') && !q.includes('token') && !q.includes('offset'), q);
}
console.log('issues-model ok');
