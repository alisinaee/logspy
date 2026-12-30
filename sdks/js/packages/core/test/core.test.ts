import assert from 'node:assert/strict';
import test from 'node:test';
import {
  AtomRegistry,
  HistoryBuffer,
  LOGSPY_JS_VERSION,
  LogSpyClient,
  REDACTED,
  buildJoinWsUrl,
  buildRoomCreateUrl,
  formatDeviceName,
  formatRouteMarker,
  normalizeServerAddress,
  redactHeaders,
  redactJsonValue,
  redactUrl,
} from '../src/index.ts';

test('device name and protocol URLs follow wire protocol v1', () => {
  assert.equal(formatDeviceName('web', '0', LOGSPY_JS_VERSION), `web/0 logspy-js/${LOGSPY_JS_VERSION}`);
  assert.equal(
    formatDeviceName('ios', '18.0', LOGSPY_JS_VERSION, 'logspy-rn'),
    `ios/18.0 logspy-rn/${LOGSPY_JS_VERSION}`,
  );

  const createUrl = buildRoomCreateUrl({
    server: '192.168.1.20:6752',
    deviceName: `web/0 logspy-js/${LOGSPY_JS_VERSION}`,
    project: 'shop',
    title: 'Storefront',
  });
  assert.match(createUrl, /^http:\/\/192\.168\.1\.20:6752\/api\/v1\/room\/create\?/);
  assert.match(createUrl, /group=shop/);
  assert.match(createUrl, /title=Storefront/);

  const wsUrl = buildJoinWsUrl({
    server: 'https://dbg.example.com/logspy',
    address: 'room-1',
    clientId: 'abc123def45',
    secret: 'topsecret',
  });
  assert.match(wsUrl, /^wss:\/\/dbg\.example\.com\/logspy\/api\/v1\/ws\/room\/join\?/);
  assert.match(wsUrl, /address=room-1/);
  assert.match(wsUrl, /forceCreate=true/);
  assert.match(wsUrl, /useSecret=true/);
});

test('redacts headers, query params, userinfo, and nested JSON keys', () => {
  const headers = redactHeaders([
    ['Authorization', 'Bearer live-token'],
    ['X-Api-Key', 'secret-key'],
    ['Accept', 'application/json'],
  ]);
  assert.deepEqual(headers, [
    ['Authorization', REDACTED],
    ['X-Api-Key', REDACTED],
    ['Accept', 'application/json'],
  ]);

  const url = redactUrl('https://user:pw@example.com/login?access_token=abc&page=2');
  assert.ok(!url.includes(':pw@'), url);
  assert.ok(!url.includes('access_token=abc'), url);
  assert.ok(url.includes('page=2'), url);

  const body = redactJsonValue({
    user: 'ali',
    accessToken: 'jwt-123',
    nested: { password: 'pw', items: [{ otp: '1234', ok: true }] },
  }) as Record<string, unknown>;
  assert.equal(body.user, 'ali');
  assert.equal(body.accessToken, REDACTED);
  const nested = body.nested as Record<string, unknown>;
  assert.equal(nested.password, REDACTED);
  assert.deepEqual(nested.items, [{ otp: REDACTED, ok: true }]);
});

test('encodes atoms and resolves expandable object details', () => {
  const registry = new AtomRegistry();
  assert.equal(registry.toAtom(null).type, 'null');
  assert.equal(registry.toAtom(true).type, 'boolean');
  assert.equal(registry.toAtom(Number.NaN).value, 'NaN');
  assert.equal(registry.toAtom(42n).value, '42n');
  assert.equal(registry.toAtom(new Error('boom')).type, 'error');

  const objAtom = registry.toAtom({ a: 1, b: 'hi' });
  assert.equal(objAtom.type, 'atom');
  assert.ok(objAtom.__atomId);
  const detail = registry.resolveDetail(objAtom.__atomId);
  assert.equal(detail.a.value, 1);
  assert.equal(detail.b.value, 'hi');
  assert.deepEqual(registry.resolveDetail('missing'), {});
});

test('history buffer replays messages after latestId and enforces bound', () => {
  const buf = new HistoryBuffer(3);
  buf.push({ role: 'client', type: 'console', data: { id: 'm1' } });
  buf.push({ role: 'client', type: 'console', data: { id: 'm2' } });
  buf.push({ role: 'client', type: 'console', data: { id: 'm3' } });
  buf.push({ role: 'client', type: 'console', data: { id: 'm4' } });

  assert.equal(buf.length, 3);
  assert.deepEqual(
    buf.since('m2').map((m) => m.data.id),
    ['m3', 'm4'],
  );
  assert.deepEqual(
    buf.since('unknown').map((m) => m.data.id),
    ['m2', 'm3', 'm4'],
  );
});

test('route marker joins parts with U+001F', () => {
  const marker = formatRouteMarker({
    operation: 'push',
    kind: 'page',
    name: 'checkout',
    address: '/checkout',
    timeMs: 123456,
  });
  assert.equal(marker, '[ROUTE]\x1fpush\x1fpage\x1fcheckout\x1f/checkout\x1f\x1f123456');
});

test('disabled LogSpyClient is a safe no-op', () => {
  const client = new LogSpyClient({ enabled: false, server: 'localhost:6752' });
  assert.equal(client.isEnabled, false);
  client.start();
  client.log('info', ['hello']);
  client.route('push', 'page', 'home', '/');
  assert.equal(client.historyLength, 0);
  client.stop();
});

test('normalizeServerAddress strips many trailing slashes in linear time', () => {
  const start = performance.now();
  const res = normalizeServerAddress(`https://example.com${'/'.repeat(50000)}`);
  const elapsed = performance.now() - start;
  assert.deepEqual(res, { api: 'example.com', secure: true });
  assert.ok(elapsed < 50, `expected linear time, got ${elapsed}ms`);
});
