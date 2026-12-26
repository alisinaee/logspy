// The rules must hide what the Flutter package hides, and nothing the client
// sends may skip them.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import {
  DEFAULT_REDACTED_HEADERS,
  DEFAULT_REDACTED_KEYS,
  DEFAULT_REDACT_PATTERNS,
  LogSpyClient,
  Scrubber,
  redactUrl,
} from '../src/index.ts';
import type { LogSpyPattern, RequestItem } from '../src/index.ts';
import { applyPatterns, hideSplitParts } from '../src/patterns.ts';
import { buildKeySet, redactBody } from '../src/redact.ts';

const read = (name: string) =>
  JSON.parse(
    readFileSync(
      new URL(`../../../../../packages/logspy/test/format/${name}`, import.meta.url),
      'utf8',
    ),
  );
const names = buildKeySet([...DEFAULT_REDACTED_KEYS, ...DEFAULT_REDACTED_HEADERS]);
const keys = buildKeySet(DEFAULT_REDACTED_KEYS);

test('the shared text cases of every SDK', () => {
  for (const { in: text, out, enable = [] } of read('vectors.json')) {
    const patterns = new Set([...DEFAULT_REDACT_PATTERNS, ...enable] as LogSpyPattern[]);
    assert.equal(applyPatterns(text, patterns, names), out, text);
    assert.equal(applyPatterns(out, patterns, names), out, `again: ${text}`);
  }
});

test('the shared log-call cases of every SDK', () => {
  for (const { in: parts, out } of read('vectors_parts.json')) {
    const patterns = new Set(DEFAULT_REDACT_PATTERNS);
    const hidden = hideSplitParts(parts, patterns, names).map((part) =>
      typeof part === 'string' ? applyPatterns(part, patterns, names) : part,
    );
    assert.deepEqual(hidden, out, JSON.stringify(parts));
  }
});

test('bodies: JSON, forms and multipart, also broken ones', () => {
  const cases: Array<[string, string, string?]> = [
    [
      '{"a":[{"Password":"s1","n":{"TOKEN":12,"secret":{"x":["}"]},"pwd":null}}]}',
      '{"a":[{"Password":"<redacted>","n":{"TOKEN":"<redacted>","secret":"<redacted>","pwd":"<redacted>"}}]}',
    ],
    ['{ "z": 1.0, "password" : "p\\"w", "big": 12345678901234567890 }', '{ "z": 1.0, "password" : "<redacted>", "big": 12345678901234567890 }'],
    ['{"pass\\u0077ord":"s"}', '{"pass\\u0077ord":"<redacted>"}'],
    ['{"password":"hunter2', '{"password":"<redacted>"'],
    ['[{"token":hunter2,,', '[{"token":"<redacted>",,'],
    ['42["auth",{"token":"hunter2"}]', '42["auth",{"token":"<redacted>"}]'],
    ['user=a&password=hunter2&client%5Fsecret=hunter2', 'user=a&password=<redacted>&client%5Fsecret=<redacted>'],
    ['a=1&password=hunter2&b=2\nc=3&token=hunter2\nhunter2\nd=4', 'a=1&password=<redacted>&b=2\nc=3&token=<redacted>\nd=4'],
    ['user=a\npassword=hunter2\nhunter2 more\nnote=hi\ntoken=@t.txt (3 bytes)', 'user=a\npassword=<redacted>\nnote=hi\ntoken=@t.txt (3 bytes)', 'multipart/form-data; boundary=x'],
    [
      '--b\r\ncontent-disposition: form-data; name="password"\r\n\r\nhunter2\r\nhunter2\r\n--b\r\ncontent-disposition: form-data; name="a"\r\n\r\n1\r\n--b--',
      '--b\r\ncontent-disposition: form-data; name="password"\r\n\r\n<redacted>\r\n--b\r\ncontent-disposition: form-data; name="a"\r\n\r\n1\r\n--b--',
      'multipart/form-data; boundary=b',
    ],
    ['{"a":1}', '{"a":1}'],
    ['{"note":"the password is safe"}', '{"note":"the password is safe"}'],
    ['<p>pwd</p>', '<p>pwd</p>'],
  ];
  for (const [body, out, type] of cases) assert.equal(redactBody(body, keys, type), out, body);
  for (const body of ['{', '"', '{"password"', '{"password":', '{"password":}', '\\"\\']) {
    assert.doesNotThrow(() => redactBody(body, keys), body);
  }
});

test('URLs, also relative ones, fragments and passwords with an @', () => {
  assert.equal(redactUrl('/login?token=hunter2&page=2'), '/login?token=%3Credacted%3E&page=2');
  assert.equal(
    redactUrl('https://a.test/x?accessToken=s1&page=2#idToken=s2'),
    'https://a.test/x?accessToken=%3Credacted%3E&page=2#idToken=%3Credacted%3E',
  );
  assert.equal(redactUrl('https://bob:p@hunter2@a.test/x'), 'https://bob:%3Credacted%3E@a.test/x');
  assert.equal(redactUrl('https://a.test/p?q=a%20b&page=2'), 'https://a.test/p?q=a%20b&page=2');
  assert.equal(redactUrl('https://a.test/p?token=a&token=b').match(/redacted/g)?.length, 2);
  const url = new Scrubber().url('/x?q=password%3Dhunter2&n=1');
  assert.equal(url, '/x?q=%3Credacted%3E&n=1');
});

// A server and a socket that keep what the client sends.
function connected(config = {}) {
  const sent: string[] = [];
  const sockets: FakeSocket[] = [];
  class FakeSocket extends EventTarget {
    static OPEN = 1;
    readyState = 1;
    constructor() {
      super();
      sockets.push(this);
    }
    send(text: string) {
      sent.push(text);
    }
    close() {}
  }
  const saved = { fetch: globalThis.fetch, WebSocket: globalThis.WebSocket };
  globalThis.WebSocket = FakeSocket as unknown as typeof WebSocket;
  globalThis.fetch = async () => Response.json({ data: { address: 'room' } });
  const client = new LogSpyClient({ enabled: true, server: 'x:1', ...config });
  const say = (type: string, content: unknown) =>
    sockets[0].dispatchEvent(
      new MessageEvent('message', { data: JSON.stringify({ type, content }) }),
    );
  const ask = (type: string, data: unknown) =>
    say('message', { from: { address: 'd', userId: 'Debugger' }, data: { type, data } });
  return {
    client,
    sent,
    ask,
    async start() {
      client.start();
      while (sockets.length === 0) await new Promise((done) => setTimeout(done, 1));
      say('connect', { selfConnection: { address: 'me' }, roomConnections: [] });
    },
    stop() {
      client.stop();
      Object.assign(globalThis, saved);
    },
    last: () => JSON.parse(sent[sent.length - 1]).content.data,
  };
}

const request: RequestItem = {
  id: '1',
  method: 'POST',
  url: 'https://a.test/login',
  requestType: 'fetch',
  requestHeader: null,
  requestPayload: null,
  postData: null,
  withCredentials: false,
  status: 200,
  statusText: 'OK',
  readyState: 4,
  response: null,
  responseReason: null,
  responseType: '',
  responseHeader: null,
  startTime: 0,
  endTime: 1,
  costTime: 1,
};

test('no secret leaves the client, live or from the history', async () => {
  const room = connected();
  try {
    room.client.identify('sara', { plan: 'pro', token: 'hunter2' });
    await room.start();
    const { client, sent, ask } = room;
    const error = new Error('charge failed for https://svc:hunter2@pay.test?access_token=hunter2');
    client.log('info', ['token:', 'hunter2'], '/reset?token=hunter2');
    client.log('info', ['user %s password: %s', 'sara', 'hunter2']);
    client.log('info', ['Authorization: Bearer hunter2.123456']);
    client.log('info', ['{"password":"hunter2"}', () => 'password="hunter2"', error]);
    client.log('info', [{ password: 'hunter2', deep: { apiKey: 'hunter2', note: 'pin=hunter2' } }]);
    client.log('info', [['token=hunter2', { otp: 'hunter2' }]]);
    client.route('push', 'page', 'reset', '/reset?token=hunter2');
    client.network({
      ...request,
      url: '/login?api_key=hunter2',
      requestHeader: [
        ['Authorization', 'hunter2'],
        ['token', 'hunter2'],
        ['Referer', 'https://a.test/?token=hunter2'],
        ['content-type', 'application/json'],
      ],
      requestPayload: '{"user":"sara","password":"hunter2"}',
      postData: 'user=sara&password=hunter2',
      response: { user: 'sara', refresh_token: 'hunter2' },
      responseHeader: [['Set-Cookie', 'hunter2']],
      responseReason: 'token=hunter2',
    });
    client.network({ ...request, requestPayload: [['password', 'hunter2'], ['a', '1']] });
    client.setStorageProvider(() => [
      { name: 'auth.token', value: 'hunter2' },
      { name: 'session', value: '{"user":"sara","accessToken":"hunter2"}' },
    ]);
    ask('refresh', 'localStorage');
    // Every object that can be opened in the panel, at any depth.
    const opened = new Set<string>();
    for (let round = 0; round < 4; round += 1) {
      for (const [, id] of sent.join('\n').matchAll(/"__atomId":"(\w+)"/g)) {
        if (!opened.has(id)) ask('atom-detail', id);
        opened.add(id);
      }
    }
    assert.ok(opened.size >= 4, `${opened.size} objects`);
    ask('debugger-online', {});

    const all = sent.join('\n');
    assert.ok(!all.includes('hunter2'), all.split('\n').find((line) => line.includes('hunter2')));
    for (const kept of ['sara', 'pro', 'charge failed', '/login', 'push', '"a","1"']) {
      assert.ok(all.includes(kept), kept);
    }
  } finally {
    room.stop();
  }
});

test('the route marker keeps its parts', async () => {
  const room = connected();
  try {
    await room.start();
    room.client.route('push', 'page', 'reset', '/reset?token=hunter2');
    const parts = room.last().data.logs[0].value.split('\x1f');
    assert.equal(parts.length, 7);
    assert.equal(parts[4], '/reset?token=<redacted>');
    assert.match(parts[6], /^\d{13}$/);
  } finally {
    room.stop();
  }
});

test('of a body over the limit only the start is sent', async () => {
  const room = connected({ maxBodyBytes: 20 });
  try {
    await room.start();
    room.client.network({ ...request, requestPayload: `{"password":"hunter2-${'é'.repeat(50)}"}` });
    const { data } = room.last();
    assert.equal(data.requestPayload, '{"password":"<redacted>"');
    assert.deepEqual(data.requestTruncated, { kept: 20, total: 123 });
    room.client.network({ ...request, requestPayload: 'short' });
    assert.equal('requestTruncated' in room.last().data, false);
  } finally {
    room.stop();
  }
});

test('the app chooses its own names and patterns', () => {
  const own = new Scrubber({ redactBodyKeys: ['loyalty'], redactPatterns: ['phone'] });
  assert.equal(own.body('{"loyalty":"x","token":"y"}'), '{"loyalty":"<redacted>","token":"y"}');
  assert.equal(own.text('call 09123456789'), 'call <redacted>');
});

test('a 5 MB body is read quickly', () => {
  const rows = Array.from({ length: 40000 }, (_, id) => ({ id, name: `row ${'x'.repeat(100)}` }));
  const body = JSON.stringify([...rows, { password: 'hunter2' }]);
  const start = performance.now();
  assert.ok(!new Scrubber().body(body).includes('hunter2'));
  assert.ok(performance.now() - start < 3000);
});
