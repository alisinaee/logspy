// What the browser hooks record must reach the server without secrets, and the
// app must get its own values untouched.
import assert from 'node:assert/strict';
import test from 'node:test';
import { initLogSpyWeb } from '../src/index.ts';

test('fetch, console, errors and storage are sent without secrets', async () => {
  const sent: string[] = [];
  const sockets: EventTarget[] = [];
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
  const seen: Array<{ url: string; body: unknown }> = [];
  const page = new EventTarget() as EventTarget & { fetch: typeof fetch };
  const fakeFetch = async (input: unknown, init?: RequestInit) => {
    const url = String(input);
    if (url.includes('/room/create')) return Response.json({ data: { address: 'room' } });
    seen.push({ url, body: init?.body });
    if (url.includes('/down')) throw new TypeError('failed: https://a.test/down?token=hunter2');
    return new Response('{}', { headers: { 'content-type': 'application/json' } });
  };
  page.fetch = fakeFetch as typeof fetch;
  const items: Record<string, string> = { accessToken: 'hunter2', theme: 'dark' };
  const names = ['window', 'fetch', 'WebSocket', 'localStorage', 'location'];
  const saved = names.map((name) => Object.getOwnPropertyDescriptor(globalThis, name));
  const values: unknown[] = [
    page,
    fakeFetch,
    FakeSocket,
    {
      length: 2,
      key: (i: number) => Object.keys(items)[i],
      getItem: (name: string) => items[name],
    },
    { pathname: '/pay' },
  ];
  names.forEach((name, i) =>
    Object.defineProperty(globalThis, name, { value: values[i], configurable: true, writable: true }),
  );
  const print = console.info;
  const printed: unknown[][] = [];
  console.info = (...args: unknown[]) => printed.push(args);
  const spy = initLogSpyWeb({ enabled: true, server: 'spy:1' });
  try {
    while (sockets.length === 0) await new Promise((done) => setTimeout(done, 1));
    const say = (type: string, content: unknown) =>
      sockets[0].dispatchEvent(
        new MessageEvent('message', { data: JSON.stringify({ type, content }) }),
      );
    say('connect', { selfConnection: { address: 'me' }, roomConnections: [] });

    const body = '{"user":"sara","password":"hunter2"}';
    const init = { method: 'POST', body, headers: { Authorization: 'Bearer hunter2' } };
    await window.fetch('/login?token=hunter2', init);
    await assert.rejects(window.fetch('/down?token=hunter2', init), /hunter2/);
    console.info('token:', 'hunter2', { password: 'hunter2', user: 'reza' });
    const crash = Object.assign(new Event('error'), { error: new Error('pin=hunter2 crashed') });
    page.dispatchEvent(crash);
    say('message', {
      from: { address: 'd', userId: 'Debugger' },
      data: { type: 'refresh', data: 'localStorage' },
    });

    const all = sent.join('\n');
    assert.ok(!all.includes('hunter2'), sent.find((line) => line.includes('hunter2')));
    for (const kept of ['sara', 'reza', '/login', '/down', 'crashed', 'theme', 'dark']) {
      assert.ok(all.includes(kept), kept);
    }
    // The app itself sends and prints what it always did.
    assert.deepEqual(
      seen.filter((r) => !String(r.url).includes('/api/v1/settings')),
      [
        { url: '/login?token=hunter2', body },
        { url: '/down?token=hunter2', body },
      ],
    );
    assert.deepEqual(printed, [['token:', 'hunter2', { password: 'hunter2', user: 'reza' }]]);
  } finally {
    spy.dispose();
    console.info = print;
    names.forEach((name, i) => {
      const before = saved[i];
      if (before) Object.defineProperty(globalThis, name, before);
      else Reflect.deleteProperty(globalThis, name);
    });
  }
});
