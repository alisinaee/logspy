import assert from 'node:assert/strict';
import { cullEdges, cullItems, visibleWorldRect } from './flow-cull.js';

// 5,000 screens in a row, 300 apart, each 248 wide.
const items = Array.from({ length: 5000 }, (_, i) => ({ id: i, x: i * 300, y: 40, w: 248, h: 140 }));
const edges = items.slice(1).map((it, i) => ({ id: i, x1: i * 300 + 248, y1: 100, x2: it.x, y2: 100 }));

// At the start, 800 px wide, no zoom: only the first few nodes.
let rect = visibleWorldRect({ x: 24, y: 28 }, 1, { width: 800, height: 480 });
const first = cullItems(items, rect);
assert.ok(first.length > 0 && first.length < 10, `start shows ${first.length}`);
assert.equal(first[0].id, 0);
assert.ok(cullEdges(edges, rect).length < 10);

// Panned far to the right (pan is negative), node 2500 is in view.
rect = visibleWorldRect({ x: -2500 * 300, y: 0 }, 1, { width: 800, height: 480 });
const mid = cullItems(items, rect);
assert.ok(mid.some((i) => i.id === 2500));
assert.ok(!mid.some((i) => i.id === 0));
assert.ok(mid.length < 12);

// Zoomed out to 35%, more fits, but still not all of them.
rect = visibleWorldRect({ x: 0, y: 0 }, 0.35, { width: 800, height: 480 });
const out = cullItems(items, rect);
assert.ok(out.length > first.length && out.length < 60, `zoomed out shows ${out.length}`);

// A node that is only partly in view is kept; the order is kept.
rect = { left: 100, top: 0, right: 200, bottom: 300 };
assert.deepEqual(cullItems(items, rect).map((i) => i.id), [0]);

// A bad zoom does not throw.
assert.ok(Number.isFinite(visibleWorldRect({ x: 0, y: 0 }, 0, { width: 10, height: 10 }).right));
console.log('flow-cull selftest passed');
