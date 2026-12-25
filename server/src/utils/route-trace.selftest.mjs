import assert from 'node:assert/strict';
import { buildRouteTrace, routeSpans } from './route-trace.js';

const route = (op, kind, name, address, time, index) => ({
  index,
  time,
  text: `[ROUTE]\x1f${op}\x1f${kind}\x1f${name}\x1f${address}\x1f\x1f${time}`,
});

const log = (text, time, index, url = '') => ({
  index,
  time,
  url,
  text,
});

// 1. Pop closes the product span and resumes the parent page span.
{
  const entries = [
    route('push', 'page', '/home', '/home', 100, 0),
    log('on home 1', 120, 1, '/home'),
    route('push', 'page', '/product', '/product', 200, 2),
    log('on product', 220, 3, '/product'),
    route('pop', 'page', '/product', '/product', 300, 4),
    log('on home 2', 320, 5, '/home'),
    route('open', 'page', '/lab', '/lab', 400, 6),
    log('on lab', 420, 7, '/lab'),
  ];
  const nodes = buildRouteTrace(entries);
  const home = nodes.find((n) => n.address === '/home');
  const product = nodes.find((n) => n.address === '/product');
  const lab = nodes.find((n) => n.address === '/lab');

  const productSpans = routeSpans(nodes, product.id);
  assert.deepEqual(productSpans, [
    { start: 200, end: 300, startIndex: 2, endIndex: 4 },
  ]);

  const homeSpans = routeSpans(nodes, home.id);
  assert.deepEqual(homeSpans, [
    { start: 100, end: 200, startIndex: 0, endIndex: 2 },
    { start: 300, end: 400, startIndex: 4, endIndex: 6 },
  ]);

  const labSpans = routeSpans(nodes, lab.id);
  assert.deepEqual(labSpans, [
    {
      start: 400,
      end: Number.POSITIVE_INFINITY,
      startIndex: 6,
      endIndex: Number.POSITIVE_INFINITY,
    },
  ]);
}

// 2. remove /login within 1.5s is preserved as its own step and does not cut /home.
{
  const entries = [
    route('push', 'page', '/login', '/login', 100, 0),
    route('push', 'page', '/home', '/home', 200, 1),
    route('remove', 'page', '/login', '/login', 250, 2),
    log('on home', 300, 3, '/home'),
  ];
  const nodes = buildRouteTrace(entries);
  assert.equal(nodes.length, 3);
  assert.equal(nodes[2].operation, 'remove');
  const home = nodes[1];
  assert.deepEqual(routeSpans(nodes, home.id), [
    {
      start: 200,
      end: Number.POSITIVE_INFINITY,
      startIndex: 1,
      endIndex: Number.POSITIVE_INFINITY,
    },
  ]);
}

// 3. Same-millisecond shell + page steps keep distinct index spans.
{
  const entries = [
    route('push', 'page', '/shell', '/shell', 1000, 0),
    route('push', 'page', '/shell/home', '/shell/home', 1000, 1),
    log('on home', 1050, 2, '/shell/home'),
  ];
  const nodes = buildRouteTrace(entries);
  assert.equal(nodes.length, 2);
  assert.deepEqual(routeSpans(nodes, nodes[0].id), [
    { start: 1000, end: 1000, startIndex: 0, endIndex: 1 },
  ]);
  assert.deepEqual(routeSpans(nodes, nodes[1].id), [
    {
      start: 1000,
      end: Number.POSITIVE_INFINITY,
      startIndex: 1,
      endIndex: Number.POSITIVE_INFINITY,
    },
  ]);
}

// 4. Same page opened twice within 1.5s is not collapsed for exact [ROUTE] markers.
{
  const entries = [
    route('push', 'page', '/home', '/home', 1000, 0),
    route('push', 'page', '/home', '/home', 1200, 1),
  ];
  const nodes = buildRouteTrace(entries);
  assert.equal(nodes.length, 2);
}

// 5. Lines logged before the first route step get a synthetic leading node.
{
  const entries = [
    log('boot 1', 50, 0, '/splash'),
    log('boot 2', 80, 1, '/splash'),
    route('push', 'page', '/home', '/home', 100, 2),
  ];
  const nodes = buildRouteTrace(entries);
  assert.equal(nodes.length, 2);
  assert.equal(nodes[0].name, '/splash');
  assert.deepEqual(routeSpans(nodes, nodes[0].id), [
    { start: 50, end: 100, startIndex: 0, endIndex: 2 },
  ]);
}

// 6. Node IDs stay stable when earlier lines or route steps shift positions.
{
  const withIds = (list) => list.map((item, index) => ({ ...item, index }));
  const full = withIds([
    route('push', 'page', '/login', '/login', 100, 0),
    log('old', 120, 1, '/login'),
    route('push', 'page', '/home', '/home', 200, 2),
    log('home 1', 220, 3, '/home'),
  ]);
  const homeFull = buildRouteTrace(full).find((n) => n.address === '/home');

  const trimmed = withIds([
    log('still old', 150, 0, '/login'),
    route('push', 'page', '/home', '/home', 200, 1),
    log('home 1', 220, 2, '/home'),
    log('home 2', 240, 3, '/home'),
  ]);
  const homeTrimmed = buildRouteTrace(trimmed).find(
    (n) => n.address === '/home',
  );
  assert.equal(homeTrimmed.id, homeFull.id);
  assert.deepEqual(routeSpans(buildRouteTrace(trimmed), homeFull.id), [
    {
      start: 200,
      end: Number.POSITIVE_INFINITY,
      startIndex: 1,
      endIndex: Number.POSITIVE_INFINITY,
    },
  ]);

  // Distinct entry.id keeps identical same-ms steps distinguishable after trimming.
  const pair = withIds([
    { ...route('push', 'page', '/dup', '/dup', 500, 0), id: 'a' },
    { ...route('push', 'page', '/dup', '/dup', 500, 1), id: 'b' },
  ]);
  const secondFull = buildRouteTrace(pair)[1];
  const afterDrop = buildRouteTrace(withIds([pair[1]]));
  assert.equal(afterDrop[0].id, secondFull.id);
}

console.log('route-trace selftest passed');
