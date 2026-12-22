/**
 * LOGSPY demo relay.
 *
 * The live demo runs on static hosting with no server. This script stands in
 * for the LOGSPY server engine inside the browser: it answers the REST calls
 * and WebSocket rooms that the SDK and the panel make to the sentinel host
 * `relay.logspy.demo`, and leaves every other request alone.
 *
 * Tabs and iframes of the same origin share the rooms:
 * - a BroadcastChannel carries the socket frames between them;
 * - localStorage holds the room registry, with a heartbeat per room and per
 *   connection, so a room whose page went away drops out after ~10 s;
 * - IndexedDB keeps uploaded recordings.
 *
 * Frames follow the engine's JSON shapes: `{type, createdAt, requestId, content}`.
 *
 * Load it as a classic script before any app code.
 */

const HOST = 'relay.logspy.demo';
const KEY = 'logspy-relay:';
const CHANNEL = 'logspy-relay';
/** A room or connection without a heartbeat for this long is gone. */
const STALE_MS = 10_000;
/** Heartbeat interval. */
const BEAT_MS = 2_000;
/** An owned room with nobody in it closes after this long, as in the engine. */
const EMPTY_ROOM_MS = 60_000;
/** Registry entries older than this are removed. */
const GC_MS = 60_000;

// ---------------------------------------------------------------------------
// Types, in the engine's JSON field order.

interface Connection {
  address: string;
  createdAt: string;
  userId: string;
  name: string;
}

interface Info {
  name: string;
  group: string;
  tags: Record<string, string>;
  address: string;
  secret: string;
  useSecret: boolean;
  createdAt: string;
  activeAt: string;
  connections: Connection[];
}

interface RoomEntry {
  info: Omit<Info, 'connections'>;
  owner: string;
  beat: number;
  emptySince?: number;
}

interface ConnEntry {
  connection: Connection;
  ctx: string;
  beat: number;
}

type Envelope =
  | { k: 'room'; room: string; exclude?: string; frame: string }
  | { k: 'to'; to: string; room: string; frame: string }
  | { k: 'close'; room: string; frame: string }
  /** Not delivered to sockets: lets the demo pages see uploads and replays. */
  | { k: 'rest'; op: 'upload' | 'download'; fileId: string; tags: Record<string, string> };

interface HttpResult {
  status: number;
  headers: Record<string, string>;
  body: string;
}

declare global {
  interface Window {
    __logspyRelay?: boolean;
  }
}

// ---------------------------------------------------------------------------
// Helpers

const uuid = (): string => {
  if (typeof crypto !== 'undefined' && typeof crypto.randomUUID === 'function') {
    return crypto.randomUUID();
  }
  const hex = Array.from({ length: 32 }, () => Math.floor(Math.random() * 16).toString(16)).join('');
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-4${hex.slice(13, 16)}-a${hex.slice(17, 20)}-${hex.slice(20)}`;
};

/** Addresses look like the engine's: `<uuid>.<machineId>`. */
const newAddress = (): string => `${uuid()}.local`;
const nowIso = (): string => new Date().toISOString();
const ctxId = uuid();

const isRelayUrl = (raw: string | URL): boolean => {
  try {
    return new URL(String(raw), location.href).hostname === HOST;
  } catch {
    return false;
  }
};

const frame = (type: string, content: unknown, createdAt = Date.now(), requestId = ''): string =>
  JSON.stringify({ type, createdAt, requestId, content });

/** `{type:'error'}` as the engine writes it: no createdAt, empty requestId. */
const errorFrame = (code: string, message: string): string =>
  JSON.stringify({ type: 'error', createdAt: 0, requestId: '', content: { message, code } });

const validAddress = (id: string): boolean => id.split('.').length === 2;

/** Like the engine's likeTags: every condition is a case-insensitive substring. */
const likeTags = (origin: Record<string, string>, condition: Record<string, string>): boolean => {
  const o = Object.keys(origin || {});
  const c = Object.keys(condition);
  if (o.length === 0 && c.length === 0) return true;
  if (o.length === 0 || c.length === 0) return false;
  return c.every((k) => String(origin[k] ?? '').toLowerCase().includes(String(condition[k]).toLowerCase()));
};

const queryTags = (url: URL, skip: string[] = []): Record<string, string> => {
  const tags: Record<string, string> = {};
  url.searchParams.forEach((value, key) => {
    if (!skip.includes(key) && !(key in tags)) tags[key] = value;
  });
  return tags;
};

// ---------------------------------------------------------------------------
// Registry in localStorage

const store = {
  get<T>(key: string): T | null {
    try {
      const raw = localStorage.getItem(KEY + key);
      return raw ? (JSON.parse(raw) as T) : null;
    } catch {
      return null;
    }
  },
  set(key: string, value: unknown): void {
    try {
      localStorage.setItem(KEY + key, JSON.stringify(value));
    } catch {
      /* quota or blocked storage: this tab still works on its own */
    }
  },
  remove(key: string): void {
    try {
      localStorage.removeItem(KEY + key);
    } catch {
      /* ignore */
    }
  },
  keys(prefix: string): string[] {
    const out: string[] = [];
    try {
      for (let i = 0; i < localStorage.length; i++) {
        const k = localStorage.key(i);
        if (k && k.startsWith(KEY + prefix)) out.push(k.slice(KEY.length));
      }
    } catch {
      /* ignore */
    }
    return out;
  },
};

const roomKey = (address: string) => `room:${address}`;
const connKey = (room: string, conn: string) => `conn:${room}:${conn}`;

const fresh = (beat: number) => Date.now() - beat < STALE_MS;

function liveRoom(address: string): RoomEntry | null {
  const entry = store.get<RoomEntry>(roomKey(address));
  return entry && fresh(entry.beat) ? entry : null;
}

function liveConnections(room: string): Connection[] {
  return store
    .keys(`conn:${room}:`)
    .map((k) => store.get<ConnEntry>(k))
    .filter((e): e is ConnEntry => !!e && fresh(e.beat))
    .map((e) => e.connection)
    .sort((a, b) => (a.createdAt < b.createdAt ? -1 : a.createdAt > b.createdAt ? 1 : 0));
}

function fullInfo(entry: RoomEntry): Info {
  return { ...entry.info, connections: liveConnections(entry.info.address) };
}

const ownedRooms = new Set<string>();

function createRoom(info: Omit<Info, 'connections' | 'address' | 'createdAt' | 'activeAt'>, address = newAddress()): RoomEntry {
  const at = nowIso();
  const entry: RoomEntry = {
    info: {
      name: info.name,
      group: info.group,
      tags: info.tags,
      address,
      secret: info.secret,
      useSecret: info.useSecret,
      createdAt: at,
      activeAt: at,
    },
    owner: ctxId,
    beat: Date.now(),
  };
  store.set(roomKey(address), entry);
  ownedRooms.add(address);
  return entry;
}

function touchRoom(address: string): void {
  if (!ownedRooms.has(address)) return;
  const entry = store.get<RoomEntry>(roomKey(address));
  if (!entry) return;
  entry.info.activeAt = nowIso();
  entry.beat = Date.now();
  store.set(roomKey(address), entry);
}

function closeRoom(address: string, reason: string): void {
  ownedRooms.delete(address);
  store.remove(roomKey(address));
  for (const k of store.keys(`conn:${address}:`)) store.remove(k);
  post({ k: 'close', room: address, frame: frame('close', { roomAddress: address, reason }) });
}

// ---------------------------------------------------------------------------
// Bus. BroadcastChannel skips the sender, so deliver locally as well.

const sockets = new Map<string, RelaySocket>();
let channel: BroadcastChannel | null = null;
try {
  channel = new BroadcastChannel(CHANNEL);
  channel.onmessage = (e: MessageEvent<Envelope>) => handle(e.data);
} catch {
  channel = null;
}

function post(env: Envelope): void {
  try {
    channel?.postMessage(env);
  } catch {
    /* ignore */
  }
  setTimeout(() => handle(env), 0);
}

function handle(env: Envelope): void {
  if (!env || typeof env !== 'object') return;
  for (const s of Array.from(sockets.values())) {
    const self = s.connection?.address;
    if (env.k === 'room' && s.room === env.room && self !== env.exclude) s.deliver(env.frame);
    else if (env.k === 'to' && self === env.to) s.deliver(env.frame);
    else if (env.k === 'close' && s.room === env.room) s.roomClosed(env.frame);
  }
}

// ---------------------------------------------------------------------------
// Demo devices: `app/?device=iphone|android` looks like that phone to the app,
// so the panel shows the right OS and the System tab agrees.

const DEMO_DEVICES: Record<string, { ua: string; platform: string; appVersion: string }> = {
  iphone: {
    ua: 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Mobile/15E148 Safari/604.1',
    platform: 'iPhone',
    appVersion: '5.0 (iPhone; CPU iPhone OS 18_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Mobile/15E148 Safari/604.1',
  },
  android: {
    ua: 'Mozilla/5.0 (Linux; Android 15; Pixel 9) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36',
    platform: 'Linux armv81',
    appVersion: '5.0 (Linux; Android 15; Pixel 9) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36',
  },
};

function applyDemoDevice(): void {
  let device: string | null = null;
  // Only the example app pretends to be a phone, not the pages around it.
  if (!location.pathname.includes('/app/')) return;
  try {
    device = new URLSearchParams(location.search).get('device');
  } catch {
    device = null;
  }
  const spec = device ? DEMO_DEVICES[device] : undefined;
  if (!spec) return;
  const define = (key: string, value: unknown) => {
    try {
      Object.defineProperty(navigator, key, { get: () => value, configurable: true });
    } catch {
      /* ignore */
    }
  };
  define('userAgent', spec.ua);
  define('platform', spec.platform);
  define('appVersion', spec.appVersion);
  define('maxTouchPoints', 5);
  define('userAgentData', undefined);
}

const announced = new Set<string>();

/** Tell the playground which room the device in this iframe joined. */
function announceRoom(address: string): void {
  if (announced.has(address)) return;
  announced.add(address);
  try {
    if (window.parent && window.parent !== window) {
      window.parent.postMessage({ type: 'logspy-demo-room', address }, location.origin);
    }
  } catch {
    /* ignore */
  }
}

// ---------------------------------------------------------------------------
// WebSocket

const RealWebSocket = window.WebSocket;

class RelaySocket extends EventTarget {
  static readonly CONNECTING = 0;
  static readonly OPEN = 1;
  static readonly CLOSING = 2;
  static readonly CLOSED = 3;

  readonly CONNECTING = 0;
  readonly OPEN = 1;
  readonly CLOSING = 2;
  readonly CLOSED = 3;

  readonly url: string;
  readyState = 0;
  bufferedAmount = 0;
  extensions = '';
  protocol = '';
  binaryType: BinaryType = 'blob';
  room = '';
  connection: Connection | null = null;

  private handlers: Record<string, ((ev: Event) => unknown) | null> = {
    open: null,
    message: null,
    error: null,
    close: null,
  };

  constructor(url: string | URL, _protocols?: string | string[]) {
    super();
    this.url = new URL(String(url), location.href).href;
    for (const type of Object.keys(this.handlers)) {
      this.addEventListener(type, (ev) => this.handlers[type]?.call(this, ev));
    }
    setTimeout(() => this.join(), 0);
  }

  get onopen() {
    return this.handlers.open;
  }
  set onopen(fn) {
    this.handlers.open = typeof fn === 'function' ? fn : null;
  }
  get onmessage() {
    return this.handlers.message;
  }
  set onmessage(fn) {
    this.handlers.message = typeof fn === 'function' ? fn : null;
  }
  get onerror() {
    return this.handlers.error;
  }
  set onerror(fn) {
    this.handlers.error = typeof fn === 'function' ? fn : null;
  }
  get onclose() {
    return this.handlers.close;
  }
  set onclose(fn) {
    this.handlers.close = typeof fn === 'function' ? fn : null;
  }

  /** The engine upgrades first, then reports join problems as an error frame and closes. */
  private join(): void {
    if (this.readyState !== 0) return;
    const url = new URL(this.url);
    const q = url.searchParams;
    this.readyState = 1;
    this.dispatchEvent(new Event('open'));

    if (!url.pathname.endsWith('/api/v1/ws/room/join')) {
      this.fail('UnknownError', `no route ${url.pathname}`);
      return;
    }
    const id = q.get('address') ?? '';
    if (!validAddress(id)) {
      this.fail('RoomNotFoundError', `address id ${id} is an invalid format`);
      return;
    }
    const secret = q.get('secret') ?? '';
    let entry = liveRoom(id);
    if (!entry) {
      if (q.get('forceCreate') !== 'true') {
        this.fail('RoomNotFoundError', `room ${id} not found`);
        return;
      }
      entry = createRoom({ name: '', group: '', tags: {}, secret, useSecret: q.get('useSecret') === 'true' }, id);
    }
    if (entry.info.useSecret && entry.info.secret !== secret) {
      this.fail(
        'UnknownError',
        `get room user list failed, join failed, password from connection of room ${id} is invalid`,
      );
      return;
    }

    const connection: Connection = {
      address: newAddress(),
      createdAt: nowIso(),
      userId: q.get('userId') ?? '',
      name: q.get('name') ?? '',
    };
    this.connection = connection;
    this.room = id;
    sockets.set(connection.address, this);
    this.beat();
    touchRoom(id);

    this.deliver(frame('connect', { selfConnection: connection, roomConnections: liveConnections(id) }));
    post({ k: 'room', room: id, frame: frame('join', { connection }) });
    if (connection.userId === 'Client') announceRoom(id);
  }

  /** Refresh this connection's heartbeat in the registry. */
  beat(): void {
    if (!this.connection || this.readyState !== 1) return;
    const entry: ConnEntry = { connection: this.connection, ctx: ctxId, beat: Date.now() };
    store.set(connKey(this.room, this.connection.address), entry);
  }

  send(data: unknown): void {
    if (this.readyState === 0) throw new DOMException("Failed to execute 'send' on 'WebSocket': Still in CONNECTING state.", 'InvalidStateError');
    if (this.readyState !== 1 || !this.connection) return;
    const text = typeof data === 'string' ? data : '';
    let raw: { type?: unknown; createdAt?: unknown; requestId?: unknown; content?: any };
    try {
      raw = JSON.parse(text);
    } catch (e) {
      this.deliver(errorFrame('ClientError', `message transform failed, ${String(e)}`));
      return;
    }
    if (!raw || typeof raw !== 'object') return;
    const type = String(raw.type ?? '');
    const createdAt = typeof raw.createdAt === 'number' ? raw.createdAt : 0;
    const requestId = typeof raw.requestId === 'string' ? raw.requestId : '';
    const content = raw.content ?? {};

    const entry = liveRoom(this.room);
    if (!entry) {
      this.deliver(errorFrame('RoomCloseError', `room ${this.room} is already close`));
      this.serverClose();
      return;
    }

    switch (type) {
      case 'ping':
        this.deliver(frame('pong', {}, Date.now(), requestId));
        return;
      case 'updateRoomInfo': {
        const info = content?.info;
        if (!info || typeof info !== 'object') {
          this.deliver(errorFrame('UnknownError', 'update room info content info is nil'));
          return;
        }
        const stored = store.get<RoomEntry>(roomKey(this.room)) ?? entry;
        if (typeof info.name === 'string' && info.name !== '') stored.info.name = info.name;
        if (typeof info.group === 'string' && info.group !== '') stored.info.group = info.group;
        if (info.tags && typeof info.tags === 'object' && Object.keys(info.tags).length > 0) {
          stored.info.tags = Object.fromEntries(Object.entries(info.tags).map(([k, v]) => [k, String(v)]));
        }
        stored.info.activeAt = nowIso();
        if (stored.owner === ctxId) stored.beat = Date.now();
        store.set(roomKey(this.room), stored);
        this.deliver(frame('updateRoomInfo', { info: fullInfo(stored) }, createdAt, requestId));
        return;
      }
      case 'broadcast': {
        const includeSelf = content?.includeSelf === true;
        const out = frame('broadcast', { data: content?.data ?? null, from: this.connection, includeSelf }, createdAt, requestId);
        touchRoom(this.room);
        post({ k: 'room', room: this.room, exclude: includeSelf ? undefined : this.connection.address, frame: out });
        return;
      }
      case 'message': {
        const to = content?.to;
        if (!to || typeof to !== 'object' || typeof to.address !== 'string') {
          this.deliver(errorFrame('UnknownError', "unicast message's field 'to' is empty"));
          return;
        }
        const target: Connection = {
          address: to.address,
          createdAt: String(to.createdAt ?? ''),
          userId: String(to.userId ?? ''),
          name: String(to.name ?? ''),
        };
        const out = frame('message', { data: content?.data ?? null, from: this.connection, to: target }, createdAt, requestId);
        touchRoom(this.room);
        post({ k: 'to', to: target.address, room: this.room, frame: out });
        return;
      }
      default:
        this.deliver(errorFrame('ClientError', `message type ${type} is not supported to be sent by frontend`));
    }
  }

  close(code?: number, reason?: string): void {
    if (this.readyState >= 2) return;
    this.readyState = 2;
    setTimeout(() => {
      this.leave();
      this.finish(code ?? 1005, reason ?? '', true);
    }, 0);
  }

  /** A frame from the room. */
  deliver(data: string): void {
    if (this.readyState !== 1) return;
    setTimeout(() => {
      if (this.readyState !== 1) return;
      this.dispatchEvent(new MessageEvent('message', { data, origin: new URL(this.url).origin }));
    }, 0);
  }

  /** The room closed: the engine writes `close`, then a RoomCloseError, then drops the socket. */
  roomClosed(closeFrame: string): void {
    if (this.readyState !== 1) return;
    this.deliver(closeFrame);
    this.deliver(errorFrame('RoomCloseError', `room ${this.room} left`));
    this.serverClose();
  }

  /** Drop the socket from the server side, after any queued frames. */
  serverClose(): void {
    if (this.readyState >= 2) return;
    setTimeout(() => {
      if (this.connection) {
        sockets.delete(this.connection.address);
        store.remove(connKey(this.room, this.connection.address));
      }
      this.finish(1006, '', false);
    }, 0);
  }

  /** Leave the room: other members get `leave`. */
  private leave(): void {
    const connection = this.connection;
    if (!connection || !sockets.has(connection.address)) return;
    sockets.delete(connection.address);
    store.remove(connKey(this.room, connection.address));
    post({ k: 'room', room: this.room, frame: frame('leave', { connection }) });
  }

  private fail(code: string, message: string): void {
    this.deliver(errorFrame(code, message));
    this.serverClose();
  }

  private finish(code: number, reason: string, wasClean: boolean): void {
    if (this.readyState === 3) return;
    this.readyState = 3;
    if (!wasClean) this.dispatchEvent(new Event('error'));
    this.dispatchEvent(new CloseEvent('close', { code, reason, wasClean }));
  }
}

// Real sockets keep `instanceof WebSocket`; relay sockets pass it too.
try {
  Object.setPrototypeOf(RelaySocket.prototype, RealWebSocket.prototype);
} catch {
  /* ignore */
}

// ---------------------------------------------------------------------------
// Recordings in IndexedDB, so they work across tabs.

interface LogRecord {
  createdAt: string;
  updatedAt: string;
  status: 'Saved';
  size: number;
  fileId: string;
  tags: { createdAt: string; updatedAt: string; key: string; value: string }[];
  name: string;
  content: string;
}

let dbPromise: Promise<IDBDatabase> | null = null;
function db(): Promise<IDBDatabase> {
  if (!dbPromise) {
    dbPromise = new Promise((resolve, reject) => {
      const req = indexedDB.open('logspy-relay', 1);
      req.onupgradeneeded = () => {
        if (!req.result.objectStoreNames.contains('logs')) req.result.createObjectStore('logs', { keyPath: 'fileId' });
      };
      req.onsuccess = () => resolve(req.result);
      req.onerror = () => reject(req.error);
    });
  }
  return dbPromise;
}

async function tx<T>(mode: IDBTransactionMode, run: (s: IDBObjectStore) => IDBRequest<T>): Promise<T> {
  const d = await db();
  return new Promise((resolve, reject) => {
    const req = run(d.transaction('logs', mode).objectStore('logs'));
    req.onsuccess = () => resolve(req.result);
    req.onerror = () => reject(req.error);
  });
}

async function fileId(content: string): Promise<string> {
  try {
    const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(content));
    const hex = Array.from(new Uint8Array(digest), (b) => b.toString(16).padStart(2, '0')).join('');
    return `local.${hex.slice(0, 32)}`;
  } catch {
    return `local.${uuid().replace(/-/g, '')}`;
  }
}

// ---------------------------------------------------------------------------
// REST

const json = (status: number, body: unknown): HttpResult => ({
  status,
  headers: { 'content-type': 'application/json', 'cache-control': 'no-store' },
  body: JSON.stringify(body),
});
const ok = (data: unknown) => json(200, { code: 'success', data, success: true, message: '' });
const fail = (message: string, code = 'error') => json(400, { code, data: null, success: false, message });

async function route(method: string, url: URL, request: Request | null): Promise<HttpResult> {
  const path = url.pathname.replace(/\/+$/, '');
  const at = path.indexOf('/api/v1/');
  const endpoint = at >= 0 ? path.slice(at + '/api/v1'.length) : path;
  const m = method.toUpperCase();

  if (m === 'OPTIONS') return { status: 204, headers: {}, body: '' };

  if (m === 'POST' && endpoint === '/room/create') {
    let opts: { secret?: unknown; useSecret?: unknown } = {};
    const body = request ? await request.text() : '';
    if (body) {
      try {
        opts = JSON.parse(body);
      } catch (e) {
        return fail(`parse body error ${String(e)}`);
      }
    }
    const secret = typeof opts.secret === 'string' ? opts.secret : '';
    const useSecret = opts.useSecret === true;
    if (useSecret && !secret) return fail('room use secret but secret is empty');
    const entry = createRoom({
      name: url.searchParams.get('name') ?? '',
      group: url.searchParams.get('group') ?? '',
      tags: queryTags(url),
      secret,
      useSecret,
    });
    return ok(fullInfo(entry));
  }

  if (m === 'GET' && endpoint === '/room/list') {
    const tags = queryTags(url);
    const rooms = store
      .keys('room:')
      .map((k) => store.get<RoomEntry>(k))
      .filter((e): e is RoomEntry => !!e && fresh(e.beat))
      .filter((e) => Object.keys(tags).length === 0 || likeTags(e.info.tags, tags))
      .map((e) => ({ ...fullInfo(e), secret: '-' }))
      .sort((a, b) => (a.createdAt > b.createdAt ? -1 : a.createdAt < b.createdAt ? 1 : 0));
    return ok(rooms);
  }

  if (m === 'GET' && endpoint === '/room/check') {
    const secret = url.searchParams.get('secret') ?? '';
    if (!secret) return fail("'secret' cannot be empty");
    const id = url.searchParams.get('address') ?? '';
    if (!validAddress(id)) return fail(`address id ${id} is an invalid format`);
    const entry = liveRoom(id);
    if (!entry) return fail(`room ${id} not found`, 'RoomNotFoundError');
    return entry.info.secret === secret ? ok(null) : fail('wrong secret');
  }

  // Demo mode has no password.
  if (m === 'GET' && endpoint === '/auth/status') return ok(true);
  if (m === 'POST' && endpoint === '/auth/verify') return ok({ token: 'demo', message: '', expiresIn: 0 });

  if (m === 'POST' && endpoint === '/log/upload') {
    if (!request) return fail('http: no such file');
    let form: FormData;
    try {
      form = await request.formData();
    } catch (e) {
      return fail(`request Content-Type isn't multipart/form-data: ${String(e)}`);
    }
    const file = form.get('log');
    if (!file || typeof file === 'string') return fail('http: no such file');
    const content = await file.text();
    const at = nowIso();
    const record: LogRecord = {
      createdAt: at,
      updatedAt: at,
      status: 'Saved',
      size: file.size,
      fileId: await fileId(content),
      tags: Object.entries(queryTags(url, ['page', 'size', 'from', 'to'])).map(([key, value]) => ({
        createdAt: at,
        updatedAt: at,
        key,
        value,
      })),
      name: file.name,
      content,
    };
    await tx('readwrite', (s) => s.put(record));
    post({ k: 'rest', op: 'upload', fileId: record.fileId, tags: Object.fromEntries(record.tags.map((t) => [t.key, t.value])) });
    return ok({ fileId: record.fileId, name: record.name, size: record.size, tags: record.tags.map(({ key, value }) => ({ key, value })) });
  }

  if (m === 'GET' && endpoint === '/log/list') {
    const page = Number(url.searchParams.get('page'));
    const size = Number(url.searchParams.get('size'));
    if (!page || !size) return fail('find logs need page and size');
    const tags = queryTags(url, ['page', 'size', 'from', 'to']);
    const all = (await tx<LogRecord[]>('readonly', (s) => s.getAll()))
      .filter((r) =>
        Object.entries(tags).every(([k, v]) => r.tags.some((t) => t.key === k && t.value.toLowerCase().includes(v.toLowerCase()))),
      )
      .sort((a, b) => (a.createdAt > b.createdAt ? -1 : 1));
    const data = all.slice((page - 1) * size, page * size).map(({ content: _content, ...rest }) => rest);
    return ok({ total: all.length, data });
  }

  if (m === 'GET' && endpoint === '/log/download') {
    const id = url.searchParams.get('fileId') ?? '';
    const record = await tx<LogRecord | undefined>('readonly', (s) => s.get(id));
    if (!record) return json(500, { message: 'Internal Server Error' });
    post({ k: 'rest', op: 'download', fileId: id, tags: {} });
    return {
      status: 200,
      headers: {
        'content-type': 'application/octet-stream',
        'content-disposition': `attachment; filename=${record.name}`,
      },
      body: record.content,
    };
  }

  if (m === 'DELETE' && endpoint === '/log/delete') {
    for (const id of url.searchParams.getAll('fileId')) {
      await tx('readwrite', (s) => s.delete(id));
    }
    return ok(true);
  }

  return json(404, { message: 'Not Found' });
}

async function respond(method: string, url: URL, request: Request | null): Promise<HttpResult> {
  try {
    return await route(method, url, request);
  } catch (e) {
    return json(500, { message: String(e) });
  }
}

const statusText = (status: number) =>
  ({ 200: 'OK', 204: 'No Content', 400: 'Bad Request', 404: 'Not Found', 500: 'Internal Server Error' })[status] ?? '';

// ---------------------------------------------------------------------------
// fetch

const realFetch = window.fetch.bind(window);

function relayFetch(input: RequestInfo | URL, init?: RequestInit): Promise<Response> {
  const href = typeof input === 'string' ? input : input instanceof URL ? input.href : input.url;
  if (!isRelayUrl(href)) return realFetch(input, init);
  let request: Request;
  try {
    request = new Request(input, init);
  } catch (e) {
    return Promise.reject(e);
  }
  return respond(request.method, new URL(request.url), request).then((r) => {
    const body = r.status === 204 ? null : r.body;
    const response = new Response(body, { status: r.status, statusText: statusText(r.status), headers: r.headers });
    try {
      Object.defineProperty(response, 'url', { value: request.url });
    } catch {
      /* ignore */
    }
    return response;
  });
}

// ---------------------------------------------------------------------------
// XMLHttpRequest

const RealXHR = window.XMLHttpRequest;

interface RelayState {
  method: string;
  url: URL;
  headers: Headers;
  readyState: number;
  aborted: boolean;
  result: HttpResult | null;
}

const xhrState = new WeakMap<XMLHttpRequest, RelayState>();

class RelayXHR extends RealXHR {
  open(method: string, url: string | URL, ...rest: unknown[]): void {
    if (isRelayUrl(url)) {
      xhrState.set(this, {
        method,
        url: new URL(String(url), location.href),
        headers: new Headers(),
        readyState: 1,
        aborted: false,
        result: null,
      });
      this.dispatchEvent(new Event('readystatechange'));
      return;
    }
    xhrState.delete(this);
    // Keep the caller's argument count: open(m, u) and open(m, u, undefined) differ.
    (RealXHR.prototype.open as (...a: unknown[]) => void).apply(this, [method, url, ...rest]);
  }

  setRequestHeader(name: string, value: string): void {
    const state = xhrState.get(this);
    if (state) state.headers.append(name, value);
    else super.setRequestHeader(name, value);
  }

  overrideMimeType(mime: string): void {
    if (!xhrState.get(this)) super.overrideMimeType(mime);
  }

  getResponseHeader(name: string): string | null {
    const state = xhrState.get(this);
    if (!state) return super.getResponseHeader(name);
    if (!state.result || state.readyState < 2) return null;
    const key = Object.keys(state.result.headers).find((k) => k.toLowerCase() === name.toLowerCase());
    return key ? state.result.headers[key] : null;
  }

  getAllResponseHeaders(): string {
    const state = xhrState.get(this);
    if (!state) return super.getAllResponseHeaders();
    if (!state.result || state.readyState < 2) return '';
    return Object.entries(state.result.headers)
      .map(([k, v]) => `${k.toLowerCase()}: ${v}\r\n`)
      .join('');
  }

  abort(): void {
    const state = xhrState.get(this);
    if (!state) {
      super.abort();
      return;
    }
    if (state.aborted || state.readyState === 4) return;
    state.aborted = true;
    state.readyState = 4;
    this.dispatchEvent(new Event('readystatechange'));
    state.readyState = 0;
    this.dispatchEvent(new ProgressEvent('abort'));
    this.dispatchEvent(new ProgressEvent('loadend'));
  }

  send(body?: Document | XMLHttpRequestBodyInit | null): void {
    const state = xhrState.get(this);
    if (!state) {
      super.send(body);
      return;
    }
    const method = state.method.toUpperCase();
    let request: Request | null = null;
    try {
      const hasBody = body != null && method !== 'GET' && method !== 'HEAD';
      request = new Request(state.url.href, {
        method,
        headers: state.headers,
        body: hasBody ? (body as BodyInit) : undefined,
      });
    } catch {
      request = null;
    }
    this.dispatchEvent(new ProgressEvent('loadstart'));
    void respond(method, state.url, request).then((result) => {
      if (state.aborted) return;
      state.result = result;
      const total = new TextEncoder().encode(result.body).length;
      state.readyState = 2;
      this.dispatchEvent(new Event('readystatechange'));
      state.readyState = 3;
      this.dispatchEvent(new Event('readystatechange'));
      this.dispatchEvent(new ProgressEvent('progress', { lengthComputable: true, loaded: total, total }));
      state.readyState = 4;
      this.dispatchEvent(new Event('readystatechange'));
      this.dispatchEvent(new ProgressEvent('load', { lengthComputable: true, loaded: total, total }));
      this.dispatchEvent(new ProgressEvent('loadend', { lengthComputable: true, loaded: total, total }));
    });
  }
}

/** Response getters: relay state when the request went to the relay, the native getter otherwise. */
function relayGetter(name: string, read: (state: RelayState, xhr: XMLHttpRequest) => unknown): void {
  const native = Object.getOwnPropertyDescriptor(RealXHR.prototype, name);
  Object.defineProperty(RelayXHR.prototype, name, {
    configurable: true,
    enumerable: true,
    get(this: XMLHttpRequest) {
      const state = xhrState.get(this);
      return state ? read(state, this) : native?.get?.call(this);
    },
  });
}

const done = (s: RelayState) => s.readyState === 4 && !!s.result && !s.aborted;

relayGetter('readyState', (s) => s.readyState);
relayGetter('status', (s) => (s.result && s.readyState >= 2 && !s.aborted ? s.result.status : 0));
relayGetter('statusText', (s) => (s.result && s.readyState >= 2 && !s.aborted ? statusText(s.result.status) : ''));
relayGetter('responseURL', (s) => (s.result ? s.url.href : ''));
relayGetter('responseXML', () => null);
relayGetter('responseText', (s) => (done(s) ? s.result!.body : ''));
relayGetter('response', (s, xhr) => {
  if (!done(s)) return xhr.responseType === '' || xhr.responseType === 'text' ? '' : null;
  const text = s.result!.body;
  switch (xhr.responseType) {
    case 'arraybuffer':
      return new TextEncoder().encode(text).buffer;
    case 'blob':
      return new Blob([text], { type: s.result!.headers['content-type'] ?? '' });
    case 'json':
      try {
        return JSON.parse(text);
      } catch {
        return null;
      }
    default:
      return text;
  }
});

// ---------------------------------------------------------------------------
// Heartbeats, cleanup, and leaving

function tick(): void {
  const now = Date.now();
  for (const s of Array.from(sockets.values())) s.beat();

  for (const address of Array.from(ownedRooms)) {
    const entry = store.get<RoomEntry>(roomKey(address));
    if (!entry) {
      ownedRooms.delete(address);
      continue;
    }
    entry.beat = now;
    if (liveConnections(address).length === 0) {
      entry.emptySince ??= now;
      if (now - entry.emptySince > EMPTY_ROOM_MS) {
        closeRoom(address, 'all the user of room left over 1 minutes');
        continue;
      }
    } else {
      delete entry.emptySince;
    }
    store.set(roomKey(address), entry);
  }

  // A socket whose room went away with its page gets the room's close.
  for (const s of Array.from(sockets.values())) {
    if (s.room && !ownedRooms.has(s.room) && !liveRoom(s.room)) {
      s.roomClosed(frame('close', { roomAddress: s.room, reason: 'room owner went away' }));
    }
  }

  for (const k of store.keys('')) {
    const entry = store.get<{ beat?: number }>(k);
    if (!entry || typeof entry.beat !== 'number' || now - entry.beat > GC_MS) store.remove(k);
  }
}

function goodbye(): void {
  for (const s of Array.from(sockets.values())) s.close(1001, 'page closed');
  // close() leaves on the next turn; a closing page may not get one, so leave now too.
  for (const s of Array.from(sockets.values())) {
    const connection = s.connection;
    if (!connection) continue;
    sockets.delete(connection.address);
    store.remove(connKey(s.room, connection.address));
    try {
      channel?.postMessage({ k: 'room', room: s.room, frame: frame('leave', { connection }) } satisfies Envelope);
    } catch {
      /* ignore */
    }
  }
  for (const address of Array.from(ownedRooms)) {
    ownedRooms.delete(address);
    store.remove(roomKey(address));
    for (const k of store.keys(`conn:${address}:`)) store.remove(k);
    try {
      channel?.postMessage({
        k: 'close',
        room: address,
        frame: frame('close', { roomAddress: address, reason: 'room owner went away' }),
      } satisfies Envelope);
    } catch {
      /* ignore */
    }
  }
}

// ---------------------------------------------------------------------------
// Install

function install(): void {
  if (window.__logspyRelay) return;
  window.__logspyRelay = true;

  applyDemoDevice();

  window.WebSocket = new Proxy(RealWebSocket, {
    construct(target, args, newTarget) {
      const [url, protocols] = args as [string | URL, string | string[] | undefined];
      if (isRelayUrl(url)) return new RelaySocket(url, protocols);
      return Reflect.construct(target, args, newTarget);
    },
  });
  window.fetch = relayFetch;
  window.XMLHttpRequest = RelayXHR;

  setInterval(tick, BEAT_MS);
  document.addEventListener('visibilitychange', tick);
  window.addEventListener('pagehide', goodbye);
}

install();

export {};
