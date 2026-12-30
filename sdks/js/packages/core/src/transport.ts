import { AtomRegistry } from './atoms.ts';
import { HistoryBuffer } from './buffer.ts';
import {
  buildJoinWsUrl,
  buildRoomCreateUrl,
  formatDeviceName,
  formatRouteMarker,
  normalizeServerAddress,
  randomId,
} from './protocol.ts';
import type {
  Atom,
  BodyCut,
  ClientInfo,
  ConnectionRef,
  Envelope,
  LogSpyConfig,
  LogSpyLevel,
  RequestItem,
  RoomTags,
  WireMessage,
} from './protocol.ts';
import { REDACTED, Scrubber } from './redact.ts';
import { LOGSPY_JS_VERSION } from './version.ts';

const HEARTBEAT_MS = 5000;
const HEARTBEAT_TIMEOUT_MS = 10000;
const INITIAL_RETRY_MS = 2000;
const MAX_RETRY_MS = 30000;
const DEFAULT_MAX_BODY_BYTES = 2 * 1024 * 1024;
const BODY_PREVIEW_BYTES = 200 * 1024;

export class LogSpyClient {
  readonly #config: LogSpyConfig;
  readonly #scrubber: Scrubber;
  readonly #atoms: AtomRegistry;
  readonly #history = new HistoryBuffer(5000);
  readonly #clientId = randomId();
  readonly #deviceName: string;

  #socket: WebSocket | null = null;
  #roomAddress: string | null = null;
  #selfConnection: ConnectionRef | null = null;
  #debuggerConnection: ConnectionRef | null = null;
  #heartbeatTimer: ReturnType<typeof setTimeout> | null = null;
  #timeoutTimer: ReturnType<typeof setTimeout> | null = null;
  #retryTimer: ReturnType<typeof setTimeout> | null = null;
  #retryDelay = INITIAL_RETRY_MS;
  #paused = false;
  #stopped = true;
  #user?: string;
  #traits?: Record<string, string>;
  #storageProvider: (() => Array<{ name: string; value: string }>) | null = null;

  constructor(config: LogSpyConfig) {
    this.#config = {
      project: 'default',
      title: 'Web App',
      os: 'web',
      osVersion: '0',
      sdk: 'logspy-js',
      tracking: 'always',
      remoteControl: true,
      ...config,
    };
    this.#scrubber = new Scrubber(this.#config);
    this.#atoms = new AtomRegistry(this.#scrubber);
    this.#deviceName = formatDeviceName(
      this.#config.os,
      this.#config.osVersion,
      LOGSPY_JS_VERSION,
      this.#config.sdk,
    );
  }

  get isEnabled(): boolean {
    return Boolean(this.#config.enabled && this.#config.server.trim());
  }

  get deviceName(): string {
    return this.#deviceName;
  }

  get roomAddress(): string | null {
    return this.#roomAddress;
  }

  get historyLength(): number {
    return this.#history.length;
  }

  setStorageProvider(provider: () => Array<{ name: string; value: string }>): void {
    this.#storageProvider = provider;
  }

  /** Fetches remote settings (privacy rules) from the server when available. */
  async refreshRemoteSettings(): Promise<boolean> {
    if (!this.isEnabled || typeof fetch !== 'function') return false;
    try {
      const { api: base, secure } = normalizeServerAddress(this.#config.server, this.#config.ssl);
      const scheme = secure ? 'https' : 'http';
      const project = encodeURIComponent(this.#config.project ?? 'default');
      const headers: Record<string, string> = {};
      if (this.#config.ingestKey) {
        headers['X-LogSpy-Key'] = this.#config.ingestKey;
      }
      const res = await fetch(`${scheme}://${base}/api/v1/settings?project=${project}`, { headers });
      if (!res.ok) return false;
      const body = (await res.json()) as {
        data?: { settings?: { privacy?: { headers?: string[]; keys?: string[] } } };
      };
      const privacy = body?.data?.settings?.privacy;
      if (privacy?.headers?.length) {
        this.#config.redactHeaders = [
          ...(this.#config.redactHeaders ?? []),
          ...privacy.headers,
        ];
      }
      if (privacy?.keys?.length) {
        this.#config.redactBodyKeys = [
          ...(this.#config.redactBodyKeys ?? []),
          ...privacy.keys,
        ];
      }
      return true;
    } catch {
      return false;
    }
  }

  start(): void {
    if (!this.isEnabled || !this.#stopped) return;
    this.#stopped = false;
    void this.#connect();
  }

  stop(): void {
    this.#stopped = true;
    this.#clearTimers();
    try {
      this.#socket?.close();
    } catch {
      // Never throw into host app.
    }
    this.#socket = null;
  }

  pause(): void {
    this.#paused = true;
  }

  resume(): void {
    this.#paused = false;
  }

  identify(user: string, traits?: Record<string, string>): void {
    this.#user = user;
    this.#traits = traits;
    this.#sendRoomInfo();
  }

  log(level: LogSpyLevel, args: unknown[], url = ''): void {
    if (!this.isEnabled || this.#paused) return;
    try {
      this.#console(level, this.#scrubber.parts(args).map((arg) => this.#atoms.toAtom(arg)), url);
    } catch {
      // Never throw into host app.
    }
  }

  #console(level: LogSpyLevel, logs: Atom[], url: string): void {
    try {
      const msg: WireMessage = {
        role: 'client',
        type: 'console',
        data: {
          id: randomId(),
          logType: level,
          logs,
          time: Date.now(),
          url: this.#scrubber.text(url),
        },
      };
      this.#broadcast(msg);
    } catch {
      // Never throw into host app.
    }
  }

  route(
    operation: 'push' | 'pop' | 'replace' | 'remove',
    kind: 'page' | 'dialog' | 'sheet',
    name: string,
    address: string,
  ): void {
    if (!this.isEnabled || this.#paused) return;
    // Each part on its own: read as one text, a secret at the end of the
    // address would take the separators after it along.
    const value = formatRouteMarker({
      operation,
      kind,
      name: this.#scrubber.text(name),
      address: this.#scrubber.text(address),
    });
    this.#console('debug', [{ id: randomId(), type: 'string', value }], address);
  }

  network(item: RequestItem): void {
    if (!this.isEnabled || this.#paused) return;
    try {
      const scrubber = this.#scrubber;
      const typeOf = (headers: Array<[string, string]> | null) =>
        headers?.find(([name]) => name.toLowerCase() === 'content-type')?.[1] ?? '';
      const requestType = typeOf(item.requestHeader);
      const request = this.#body(item.requestPayload, requestType);
      const response = this.#body(item.response, item.responseType || typeOf(item.responseHeader));
      const safeItem: RequestItem = {
        ...item,
        url: scrubber.url(item.url),
        requestHeader: item.requestHeader && scrubber.headers(item.requestHeader),
        responseHeader: item.responseHeader && scrubber.headers(item.responseHeader),
        requestPayload: request.value,
        postData: item.postData === null ? null : String(this.#body(item.postData, requestType).value),
        response: response.value,
        statusText: scrubber.text(item.statusText),
        responseReason: item.responseReason === null ? null : scrubber.text(item.responseReason),
        ...(request.cut && { requestTruncated: request.cut }),
        ...(response.cut && { responseTruncated: response.cut }),
      };
      this.#broadcast({
        role: 'client',
        type: 'network',
        data: safeItem as unknown as Record<string, unknown>,
      });
    } catch {
      // Never throw into host app.
    }
  }

  // Of a text over `maxBodyBytes` only the start is kept.
  #body(value: unknown, contentType: string): { value: unknown; cut?: BodyCut } {
    if (typeof value !== 'string') return { value: this.#scrubber.value(value) };
    const max = Math.max(0, this.#config.maxBodyBytes ?? DEFAULT_MAX_BODY_BYTES);
    // A character is one to three bytes.
    const total = value.length * 3 > max ? new TextEncoder().encode(value).length : 0;
    if (total <= max) return { value: this.#scrubber.body(value, contentType) };
    const start = new TextEncoder().encode(value).slice(0, Math.min(max, BODY_PREVIEW_BYTES));
    // `stream` leaves out a character that was cut in the middle.
    const kept = new TextDecoder().decode(start, { stream: true });
    return { value: this.#scrubber.body(kept, contentType), cut: { kept: start.length, total } };
  }

  #storage(): Array<{ name: string; value: string }> {
    const items = this.#storageProvider?.() ?? [];
    return items.map(({ name, value }) => ({
      name: this.#scrubber.text(name),
      value: value !== '' && this.#scrubber.isSecret(name) ? REDACTED : this.#scrubber.text(value),
    }));
  }

  #buildTags(): RoomTags {
    const tags: RoomTags = {
      title: this.#config.title ?? 'Web App',
      name: this.#deviceName,
      group: this.#config.project ?? 'default',
    };
    if (this.#config.remoteControl !== false) {
      tags.tracking = this.#paused ? 'off' : 'on';
    }
    if (this.#user) {
      tags.user = this.#scrubber.text(this.#user);
    }
    if (this.#traits && Object.keys(this.#traits).length > 0) {
      tags.traits = JSON.stringify(this.#scrubber.value(this.#traits));
    }
    return tags;
  }

  #clientInfo(): ClientInfo {
    const plugins = ['ConsolePlugin', 'NetworkPlugin', 'SystemPlugin'];
    if (this.#storageProvider) {
      plugins.push('StoragePlugin');
    }
    return {
      sdk: this.#config.sdk ?? 'logspy-js',
      isDevTools: false,
      ua: this.#deviceName,
      plugins,
    };
  }

  async #connect(): Promise<void> {
    if (this.#stopped || !this.isEnabled) return;
    try {
      if (!this.#roomAddress) {
        const createUrl = buildRoomCreateUrl({
          server: this.#config.server,
          ssl: this.#config.ssl,
          deviceName: this.#deviceName,
          project: this.#config.project ?? 'default',
          title: this.#config.title ?? 'Web App',
        });
        const secret = this.#config.secret ?? '';
        const res = await fetch(createUrl, {
          method: 'POST',
          headers: { 'content-type': 'application/json' },
          body: JSON.stringify({ useSecret: secret.length > 0, secret }),
        });
        const json = (await res.json()) as { data?: { address?: string } };
        const address = json?.data?.address;
        if (!address) {
          this.#scheduleReconnect(true);
          return;
        }
        this.#roomAddress = address;
      }

      const wsUrl = buildJoinWsUrl({
        server: this.#config.server,
        ssl: this.#config.ssl,
        address: this.#roomAddress,
        clientId: this.#clientId,
        secret: this.#config.secret,
      });

      const socket = new WebSocket(wsUrl);
      this.#socket = socket;
      socket.addEventListener('open', () => {
        this.#retryDelay = INITIAL_RETRY_MS;
        this.#resetHeartbeat();
      });
      socket.addEventListener('message', (event) => {
        this.#resetHeartbeat();
        this.#handleFrame(typeof event.data === 'string' ? event.data : '');
      });
      socket.addEventListener('close', () => this.#scheduleReconnect(false));
      socket.addEventListener('error', () => this.#scheduleReconnect(false));
    } catch {
      this.#scheduleReconnect(!this.#roomAddress);
    }
  }

  #handleFrame(raw: string): void {
    let frame: Envelope<Record<string, unknown>>;
    try {
      frame = JSON.parse(raw) as Envelope<Record<string, unknown>>;
    } catch {
      return;
    }
    if (!frame || typeof frame.type !== 'string') return;
    const content = frame.content ?? {};

    switch (frame.type) {
      case 'connect': {
        this.#selfConnection = (content.selfConnection as ConnectionRef) ?? null;
        const conns = Array.isArray(content.roomConnections)
          ? (content.roomConnections as ConnectionRef[])
          : [];
        const dbg = conns.find((c) => c?.userId === 'Debugger') ?? null;
        this.#debuggerConnection = dbg;
        this.#sendRoomInfo();
        if (dbg) this.#sendClientInfo();
        break;
      }
      case 'join': {
        const conn = content.connection as ConnectionRef | undefined;
        if (conn?.userId === 'Debugger') {
          this.#debuggerConnection = conn;
          this.#sendClientInfo();
        }
        break;
      }
      case 'leave': {
        const conn = content.connection as ConnectionRef | undefined;
        if (conn?.userId === 'Debugger') {
          this.#debuggerConnection = null;
        }
        break;
      }
      case 'message': {
        const to = content.to as ConnectionRef | undefined;
        if (
          this.#selfConnection?.address &&
          to?.address &&
          to.address !== this.#selfConnection.address
        ) {
          return;
        }
        const from = content.from as ConnectionRef | undefined;
        const data = content.data as WireMessage | undefined;
        if (from && data?.type) {
          try {
            this.#handleRequest(from, data);
          } catch {
            // A getter of the app's own object may throw.
          }
        }
        break;
      }
      case 'close':
      case 'error':
        this.#scheduleReconnect(false);
        break;
      default:
        break;
    }
  }

  #handleRequest(from: ConnectionRef, request: WireMessage): void {
    switch (request.type) {
      case 'debugger-online': {
        const latestId =
          typeof request.data?.latestId === 'string' ? request.data.latestId : '';
        for (const msg of this.#history.since(latestId)) {
          this.#sendMessage(from, msg);
        }
        break;
      }
      case 'refresh': {
        const target = request.data as unknown;
        if (
          (target === 'AppStorage' ||
            target === 'asyncStorage' ||
            target === 'mpStorage' ||
            target === 'localStorage') &&
          this.#storageProvider &&
          !this.#paused
        ) {
          this.#sendMessage(from, {
            role: 'client',
            type: 'storage',
            data: {
              id: randomId(),
              type: 'localStorage',
              action: 'get',
              data: this.#storage(),
            },
          });
        }
        break;
      }
      case 'atom-detail': {
        const atomId =
          typeof request.data === 'string'
            ? request.data
            : typeof request.data?.id === 'string'
              ? request.data.id
              : '';
        if (!atomId) return;
        this.#sendMessage(from, {
          role: 'client',
          type: `atom-detail-${atomId}`,
          data: this.#atoms.resolveDetail(atomId),
        });
        break;
      }
      case 'atom-getter': {
        const atomId = typeof request.data?.id === 'string' ? request.data.id : '';
        if (!atomId) return;
        this.#sendMessage(from, {
          role: 'client',
          type: `atom-getter-${atomId}`,
          data: { id: randomId(), type: 'null', value: null },
        });
        break;
      }
      default:
        break;
    }
  }

  #sendRoomInfo(): void {
    this.#sendEnvelope({
      type: 'updateRoomInfo',
      content: {
        info: {
          name: this.#deviceName,
          group: this.#config.project ?? 'default',
          tags: this.#buildTags(),
        },
      },
    });
  }

  #sendClientInfo(): void {
    this.#sendEnvelope({
      type: 'broadcast',
      content: {
        data: {
          role: 'client',
          type: 'client-info',
          data: this.#clientInfo(),
        },
      },
    });
  }

  #broadcast(message: WireMessage): void {
    this.#history.push(message);
    this.#sendEnvelope({
      type: 'broadcast',
      content: { data: message },
    });
  }

  #sendMessage(to: ConnectionRef, message: WireMessage): void {
    if (!this.#selfConnection) return;
    this.#sendEnvelope({
      type: 'message',
      content: {
        data: message,
        from: this.#selfConnection,
        to,
      },
    });
  }

  #sendEnvelope(frame: Envelope): void {
    try {
      if (this.#socket?.readyState === WebSocket.OPEN) {
        this.#socket.send(JSON.stringify(frame));
      }
    } catch {
      // Never throw into host app.
    }
  }

  #resetHeartbeat(): void {
    if (this.#heartbeatTimer) clearTimeout(this.#heartbeatTimer);
    if (this.#timeoutTimer) clearTimeout(this.#timeoutTimer);
    this.#heartbeatTimer = setTimeout(() => {
      this.#sendEnvelope({ type: 'ping', content: null });
    }, HEARTBEAT_MS);
    this.#timeoutTimer = setTimeout(() => {
      this.#scheduleReconnect(false);
    }, HEARTBEAT_TIMEOUT_MS);
  }

  #scheduleReconnect(resetRoom: boolean): void {
    this.#clearTimers();
    if (resetRoom) this.#roomAddress = null;
    try {
      this.#socket?.close();
    } catch {
      // Ignore close error.
    }
    this.#socket = null;
    if (this.#stopped) return;
    const wait = this.#retryDelay;
    this.#retryDelay = Math.min(this.#retryDelay * 1.5, MAX_RETRY_MS);
    this.#retryTimer = setTimeout(() => {
      void this.#connect();
    }, wait);
  }

  #clearTimers(): void {
    if (this.#heartbeatTimer) clearTimeout(this.#heartbeatTimer);
    if (this.#timeoutTimer) clearTimeout(this.#timeoutTimer);
    if (this.#retryTimer) clearTimeout(this.#retryTimer);
    this.#heartbeatTimer = null;
    this.#timeoutTimer = null;
    this.#retryTimer = null;
  }
}
