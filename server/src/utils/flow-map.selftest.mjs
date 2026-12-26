import assert from 'node:assert/strict';
import { buildRouteTrace } from './route-trace.js';
import {
  buildFlowModel,
  findStepForRef,
  findStepForTime,
  formatDurationShort,
  parseInteractionMarker,
  sliceFlowAtStep,
} from './flow-map.js';

const T0 = 1700000000000;

const logEntry = (id, time, text, logType = 'info') => ({
  id,
  time,
  logType,
  logs: [{ type: 'string', value: text }],
});

const reqEntry = (
  id,
  startTime,
  { method = 'GET', url = 'https://api.example.com/v1/items', status = 200 } = {},
) => ({
  id,
  method,
  url,
  requestType: 'fetch',
  status,
  readyState: 4,
  startTime,
  endTime: startTime + 120,
  costTime: 120,
});

// Empty model
{
  const model = buildFlowModel({ nodes: [], consoleMsg: [], networkMsg: [] });
  assert.equal(model.items.length, 0);
  assert.equal(model.edges.length, 0);
  assert.equal(model.playbackSteps.length, 0);
  assert.equal(model.totals.nodes, 0);
  const full = sliceFlowAtStep(model, 0);
  assert.equal(full.isFull, true);
  assert.equal(full.activeStep, null);
  assert.equal(findStepForTime([], T0), -1);
  assert.equal(findStepForRef([], { kind: 'error', refId: 'x' }), -1);
}

// Single page includes network requests even when start timestamp is 0
{
  const model = buildFlowModel({
    nodes: [
      {
        id: 'p1',
        time: 0,
        operation: 'push',
        kind: 'page',
        name: 'Home',
        address: '/home',
        jsonUrl: '',
        sourceIndex: 0,
      },
    ],
    consoleMsg: [logEntry('c1', T0, 'boot ok')],
    networkMsg: [reqEntry('r1', T0 + 10)],
  });
  assert.equal(model.items.length, 1);
  assert.equal(model.items[0].networkRows.length, 1);
  assert.equal(model.totals.requests, 1);
}

// Multi-page spine, modal branches, quiet/closing filtering, failed API priority, and replay sync
{
  const consoleMsg = [
    logEntry('c0', T0, '[ROUTE]\x1fpush\x1fpage\x1fHome\x1f/home\x1f\x1f' + T0, 'debug'),
    logEntry('c1', T0 + 100, '[INTERACTION]\x1ftap\x1fOpen Checkout\x1fCheckoutBtn\x1f' + (T0 + 100), 'debug'),
    logEntry('c2', T0 + 150, 'Image cache miss', 'warn'),
    logEntry('c3', T0 + 500, '[ROUTE]\x1fpush\x1fpage\x1fPreloaded\x1f/preload\x1f\x1f' + (T0 + 500), 'debug'),
    logEntry('c4', T0 + 1000, '[ROUTE]\x1fpush\x1fpage\x1fCheckout\x1f/checkout\x1f\x1f' + (T0 + 1000), 'debug'),
    logEntry('c5', T0 + 1500, 'PaymentGatewayException: 500 timeout', 'error'),
    logEntry('c6', T0 + 1700, '[ROUTE]\x1fpush\x1fdialog\x1fRetryDialog\x1f\x1f\x1f' + (T0 + 1700), 'debug'),
    logEntry('c7', T0 + 1800, 'Dialog fallback shown', 'warn'),
    logEntry('c8', T0 + 2100, '[ROUTE]\x1fpop\x1fdialog\x1fRetryDialog\x1f\x1f\x1f' + (T0 + 2100), 'debug'),
    logEntry('c9', T0 + 2500, '[ROUTE]\x1freplace\x1fpage\x1fSuccess\x1f/success\x1f\x1f' + (T0 + 2500), 'debug'),
  ];

  const nodes = [
    { id: 'home', time: T0, operation: 'push', kind: 'page', name: 'Home', address: '/home', jsonUrl: '', sourceIndex: 0 },
    { id: 'preload', time: T0 + 500, operation: 'push', kind: 'page', name: 'Preloaded', address: '/preload', jsonUrl: '', quiet: true, sourceIndex: 3 },
    { id: 'checkout', time: T0 + 1000, operation: 'push', kind: 'page', name: 'Checkout', address: '/checkout', jsonUrl: '', sourceIndex: 4 },
    { id: 'dialog', time: T0 + 1700, operation: 'push', kind: 'dialog', name: 'RetryDialog', address: '', jsonUrl: '', sourceIndex: 6 },
    { id: 'dialog-pop', time: T0 + 2100, operation: 'pop', kind: 'dialog', name: 'RetryDialog', address: '', jsonUrl: '', sourceIndex: 8 },
    { id: 'success', time: T0 + 2500, operation: 'replace', kind: 'page', name: 'Success', address: '/success', jsonUrl: '', sourceIndex: 9 },
  ];

  const networkMsg = [
    reqEntry('r-home', T0 + 120, { url: 'https://api.example.com/v1/feed', status: 200 }),
    reqEntry('r-ok', T0 + 1100, { url: 'https://api.example.com/v1/cart', status: 200 }),
    reqEntry('r-fail', T0 + 1400, { method: 'POST', url: 'https://api.example.com/v1/pay', status: 500 }),
    reqEntry('r-success', T0 + 2600, { url: 'https://api.example.com/v1/order/1', status: 200 }),
  ];

  const model = buildFlowModel({ nodes, consoleMsg, networkMsg });

  // Quiet and closing steps are excluded from visual cards.
  assert.equal(model.totals.nodes, 4);
  assert.equal(model.totals.pages, 3);
  assert.equal(model.totals.modals, 1);
  assert.equal(model.totals.errors, 1);
  assert.equal(model.totals.failedRequests, 1);

  const byId = new Map(model.items.map((item) => [item.node.id, item]));
  const home = byId.get('home');
  const checkout = byId.get('checkout');
  const dialog = byId.get('dialog');
  const success = byId.get('success');

  // Spine layout goes left to right; dialog branches underneath checkout.
  assert.ok(home.x < checkout.x && checkout.x < success.x);
  assert.equal(dialog.parentPageId, 'checkout');
  assert.equal(dialog.x, checkout.x);
  assert.ok(dialog.y > checkout.y + checkout.h);

  // Branch & spine edges exist.
  assert.equal(model.edges.filter((e) => e.kind === 'spine').length, 2);
  assert.equal(model.edges.filter((e) => e.kind === 'branch').length, 1);

  // Status & failed-request-first ordering.
  assert.equal(home.status, 'warn');
  assert.equal(home.interactions.length, 1);
  assert.equal(home.interactions[0].label, 'Open Checkout');
  assert.equal(checkout.status, 'error');
  assert.equal(checkout.failedRequests.length, 1);
  assert.equal(checkout.shortRequests[0].id, 'r-fail');
  assert.equal(checkout.shortRequests[0].failed, true);
  assert.equal(success.status, 'ok');

  // Playback steps are strictly chronological.
  for (let i = 1; i < model.playbackSteps.length; i += 1) {
    assert.ok(model.playbackSteps[i].time >= model.playbackSteps[i - 1].time);
    assert.equal(model.playbackSteps[i].index, i);
  }

  // Slicing at step 0 shows only Home.
  const s0 = sliceFlowAtStep(model, 0);
  assert.equal(s0.isFull, false);
  assert.equal(s0.activeNodeId, 'home');
  assert.equal(s0.visitedNodeIds.size, 1);
  assert.equal(s0.visitedErrorIds.size, 0);

  // Jumping to the error highlights Checkout and marks error visited.
  const errIdx = findStepForRef(model.playbackSteps, { kind: 'error', refId: 'c5' });
  assert.ok(errIdx > 0);
  const sErr = sliceFlowAtStep(model, errIdx);
  assert.equal(sErr.activeNodeId, 'checkout');
  assert.equal(sErr.activeEventRefId, 'c5');
  assert.ok(sErr.visitedErrorIds.has('c5'));
  assert.ok(sErr.visitedApiIds.has('r-fail'));
  assert.ok(!sErr.visitedNodeIds.has('success'));

  // Null step returns full graph.
  const sFull = sliceFlowAtStep(model, null);
  assert.equal(sFull.isFull, true);
  assert.equal(sFull.visitedNodeIds.size, 4);

  // Time lookup maps to the latest reached step.
  const tIdx = findStepForTime(model.playbackSteps, T0 + 1450);
  assert.equal(model.playbackSteps[tIdx].refId, 'r-fail');
}

// Helper utilities
{
  assert.deepEqual(
    parseInteractionMarker('[INTERACTION]\x1ftap\x1fPay\x1fPayBtn\x1f123'),
    { kind: 'tap', label: 'Pay', target: 'PayBtn', time: 123 },
  );
  assert.equal(parseInteractionMarker('regular log line'), null);
  assert.equal(formatDurationShort(420), '420ms');
  assert.equal(formatDurationShort(4250), '4.3s');
  assert.equal(formatDurationShort(12400), '12s');
  assert.equal(formatDurationShort(72000), '1m 12s');
  assert.equal(formatDurationShort(null), '');
}

// End-to-end integration: buildRouteTrace -> buildFlowModel
{
  const consoleMsg = [
    logEntry('e0', T0, '[ROUTE]\x1fpush\x1fpage\x1fHomePage\x1f/home\x1f\x1f' + T0, 'debug'),
    logEntry('e1', T0 + 100, 'Home loaded', 'info'),
    logEntry('e2', T0 + 500, '[ROUTE]\x1fpush\x1fpage\x1fProductDetail\x1f/product/1\x1f\x1f' + (T0 + 500), 'debug'),
    logEntry('e3', T0 + 600, 'Image cache miss', 'warn'),
    logEntry('e4', T0 + 900, '[ROUTE]\x1fpush\x1fsheet\x1fSizeSheet\x1f\x1f\x1f' + (T0 + 900), 'debug'),
    logEntry('e5', T0 + 1100, '[ROUTE]\x1fpop\x1fsheet\x1fSizeSheet\x1f\x1f\x1f' + (T0 + 1100), 'debug'),
    logEntry('e6', T0 + 1300, '[ROUTE]\x1fpush\x1fpage\x1fCheckoutPage\x1f/checkout\x1f\x1f' + (T0 + 1300), 'debug'),
    logEntry('e7', T0 + 1600, 'ChargeError: 500 upstream timeout', 'error'),
    logEntry('e8', T0 + 1900, '[ROUTE]\x1freplace\x1fpage\x1fOrderSuccess\x1f/done\x1f\x1f' + (T0 + 1900), 'debug'),
  ];
  const traceEntries = consoleMsg.map((item, index) => ({
    id: item.id,
    index,
    time: item.time,
    url: '',
    text: item.logs[0].value,
  }));
  const routeNodes = buildRouteTrace(traceEntries);
  const networkMsg = [
    reqEntry('rn1', T0 + 80, { url: 'https://api.example.com/feed', status: 200 }),
    reqEntry('rn2', T0 + 550, { url: 'https://api.example.com/products/1', status: 200 }),
    reqEntry('rn3', T0 + 1450, { method: 'POST', url: 'https://api.example.com/charge', status: 500 }),
    reqEntry('rn4', T0 + 2000, { url: 'https://api.example.com/orders/99', status: 200 }),
  ];
  const model = buildFlowModel({ nodes: routeNodes, consoleMsg, networkMsg });
  assert.equal(model.totals.nodes, 5);
  assert.equal(model.totals.pages, 4);
  assert.equal(model.totals.modals, 1);
  assert.equal(model.totals.errors, 1);
  assert.equal(model.totals.failedRequests, 1);
  assert.equal(model.edges.filter((e) => e.kind === 'spine').length, 3);
  assert.equal(model.edges.filter((e) => e.kind === 'branch').length, 1);
  const sheet = model.items.find((i) => i.title === 'SizeSheet');
  assert.ok(sheet && sheet.isModal && sheet.parentPageId);
}

// Revisited screens produce distinct spine nodes & non-overlapping windows
{
  const nodes = [
    { id: 'h1', time: T0, operation: 'push', kind: 'page', name: 'Home', address: '/home', jsonUrl: '', sourceIndex: 0 },
    { id: 'd1', time: T0 + 1000, operation: 'push', kind: 'page', name: 'Detail', address: '/detail', jsonUrl: '', sourceIndex: 2 },
    { id: 'h2', time: T0 + 2000, operation: 'back', kind: 'page', name: 'Home', address: '/home', jsonUrl: '', sourceIndex: 4 },
    { id: 'd2', time: T0 + 3000, operation: 'push', kind: 'page', name: 'Detail', address: '/detail', jsonUrl: '', sourceIndex: 6 },
  ];
  const consoleMsg = Array.from({ length: 8 }, (_, i) =>
    logEntry(`rv-${i}`, T0 + i * 400, `line ${i}`),
  );
  const networkMsg = [
    reqEntry('nr-1', T0 + 100),
    reqEntry('nr-2', T0 + 1100),
    reqEntry('nr-3', T0 + 2100),
    reqEntry('nr-4', T0 + 3100),
  ];
  const model = buildFlowModel({ nodes, consoleMsg, networkMsg });
  assert.equal(model.items.length, 4);
  assert.equal(new Set(model.items.map((i) => i.node.id)).size, 4);
  model.items.forEach((item) => {
    assert.equal(item.networkRows.length, 1);
  });
}

// Orphan modal before any page lands safely on the spine (not dropped)
{
  const model = buildFlowModel({
    nodes: [
      { id: 'm0', time: T0, operation: 'push', kind: 'dialog', name: 'StartupDialog', address: '', jsonUrl: '', sourceIndex: 0 },
      { id: 'p1', time: T0 + 500, operation: 'push', kind: 'page', name: 'Home', address: '/home', jsonUrl: '', sourceIndex: 1 },
    ],
    consoleMsg: [logEntry('m0l', T0, 'dialog open'), logEntry('p1l', T0 + 500, 'home open')],
    networkMsg: [],
  });
  assert.equal(model.items.length, 2);
  assert.equal(model.totals.pages, 2);
  assert.equal(model.items[0].parentPageId, null);
  assert.ok(Number.isFinite(model.items[0].x) && Number.isFinite(model.items[0].y));
}

// Large session (> 60 requests) caps healthy steps at 4/node while keeping 100% of failed APIs & errors
{
  const nodes = Array.from({ length: 6 }, (_, i) => ({
    id: `pg-${i}`,
    time: T0 + i * 10000,
    operation: 'push',
    kind: 'page',
    name: `Page${i}`,
    address: `/p${i}`,
    jsonUrl: '',
    sourceIndex: i * 2,
  }));
  const consoleMsg = [];
  const networkMsg = [];
  for (let i = 0; i < 6; i += 1) {
    consoleMsg.push(logEntry(`pl-${i}-0`, T0 + i * 10000, `open ${i}`, 'debug'));
    consoleMsg.push(logEntry(`pl-${i}-1`, T0 + i * 10000 + 100, `err ${i}`, 'error'));
    for (let r = 0; r < 14; r += 1) {
      networkMsg.push(reqEntry(`ok-${i}-${r}`, T0 + i * 10000 + 200 + r * 20, { status: 200 }));
    }
    networkMsg.push(reqEntry(`bad-${i}`, T0 + i * 10000 + 900, { status: 500 }));
  }
  const model = buildFlowModel({ nodes, consoleMsg, networkMsg });
  assert.equal(model.totals.requests, 90);
  const okNetSteps = model.playbackSteps.filter((s) => s.kind === 'network' && s.severity === 'ok');
  const badNetSteps = model.playbackSteps.filter((s) => s.kind === 'network' && s.severity === 'warning');
  const errSteps = model.playbackSteps.filter((s) => s.kind === 'error');
  assert.equal(okNetSteps.length, 6 * 4);
  assert.equal(badNetSteps.length, 6);
  assert.equal(errSteps.length, 6);
}

// Pending & WebSocket requests are handled cleanly
{
  const model = buildFlowModel({
    nodes: [
      { id: 'ws-p', time: T0, operation: 'push', kind: 'page', name: 'Chat', address: '/chat', jsonUrl: '', sourceIndex: 0 },
    ],
    consoleMsg: [logEntry('wc', T0, 'chat open')],
    networkMsg: [
      { id: 'pending-1', method: 'POST', url: 'https://api.example.com/send', requestType: 'fetch', status: '', readyState: 1, startTime: T0 + 100 },
      { id: 'ws-1', method: 'GET', url: 'wss://api.example.com/ws', requestType: 'websocket', status: 101, readyState: 2, startTime: T0 + 200 },
    ],
  });
  const reqs = model.items[0].shortRequests;
  assert.equal(reqs.length, 2);
  const ws = reqs.find((r) => r.id === 'ws-1');
  const pend = reqs.find((r) => r.id === 'pending-1');
  assert.equal(ws.method, 'WS');
  assert.equal(ws.failed, false);
  assert.equal(pend.failed, false);
  const pendStep = model.playbackSteps.find((s) => s.refId === 'pending-1');
  assert.ok(pendStep && pendStep.label.includes('pending'));
}

// Boundary conditions for sliceFlowAtStep, findStepForTime, findStepForRef
{
  const model = buildFlowModel({
    nodes: [
      { id: 'b1', time: T0, operation: 'push', kind: 'page', name: 'One', address: '/1', jsonUrl: '', sourceIndex: 0 },
      { id: 'b2', time: T0 + 1000, operation: 'push', kind: 'page', name: 'Two', address: '/2', jsonUrl: '', sourceIndex: 1 },
    ],
    consoleMsg: [logEntry('bc1', T0, 'one'), logEntry('bc2', T0 + 1000, 'two')],
    networkMsg: [],
  });
  assert.equal(sliceFlowAtStep(model, -1).activeNodeId, 'b1');
  assert.equal(sliceFlowAtStep(model, undefined).isFull, true);
  assert.equal(sliceFlowAtStep(model, model.playbackSteps.length).isFull, true);
  assert.equal(findStepForTime(model.playbackSteps, T0 - 500), 0);
  assert.equal(findStepForTime(model.playbackSteps, T0 + 500), 0);
  assert.equal(findStepForTime(model.playbackSteps, T0 + 1000), 1);
  assert.equal(findStepForTime(model.playbackSteps, T0 + 9999), 1);
  assert.equal(findStepForRef(model.playbackSteps, { nodeId: 'b2', time: T0 + 1200 }), 1);
  assert.equal(findStepForRef(model.playbackSteps, { time: T0 + 1200 }), 1);
}

console.log('flow-map selftest passed');
