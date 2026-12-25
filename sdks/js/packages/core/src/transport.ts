import { AtomRegistry } from './atoms.ts';
import { HistoryBuffer } from './buffer.ts';
import {
  buildJoinWsUrl,
  buildRoomCreateUrl,
  formatDeviceName,
  formatRouteMarker,
  randomId,
} from './protocol.ts';
import type {
  ClientInfo,
  ConnectionRef,
  Envelope,
  LogSpyConfig,
  LogSpyLevel,
  RequestItem,
  RoomTags,
  WireMessage,
} from './protocol.ts';
import { DEFAULT_REDACTED_HEADERS, DEFAULT_REDACTED_KEYS, redactHeaders, redactUrl } from './redact.ts';
import { LOGSPY_JS_VERSION } from './version.ts';

const HEARTBEAT_MS = 5000;
const HEARTBEAT_TIMEOUT_MS = 10000;
const INITIAL_RETRY_MS = 2000;
const MAX_RETRY_MS = 30000;

export class LogSpyClient {
  readonly #config: LogSpyConfig;
  readonly #atoms = new AtomRegistry();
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
      redactHeaders: [...DEFAULT_REDACTED_HEADERS],
      redactBodyKeys: [...DEFAULT_REDACTED_KEYS],
      redactQueryParams: [...DEFAULT_REDACTED_KEYS],
      maxBodyBytes: 2 * 1024 * 1024,
      ...config,
    };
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
      const msg: WireMessage = {
        role: 'client',
        type: 'console',
        data: {
          id: randomId(),
          logType: level,
          logs: args.map((arg) => this.#atoms.toAtom(arg)),
          time: Date.now(),
          url,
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
    this.log('debug', [formatRouteMarker({ operation, kind, name, address })], address);
  }

  network(item: RequestItem): void {
    if (!this.isEnabled || this.#paused) return;
    try {
      const safeItem: RequestItem = {
        ...item,
        url: redactUrl(item.url, this.#config.redactQueryParams),
        requestHeader: item.requestHeader
          ? redactHeaders(item.requestHeader, this.#config.redactHeaders)
          : null,
        responseHeader: item.responseHeader
          ? redactHeaders(item.responseHeader, this.#config.redactHeaders)
          : null,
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
      tags.user = this.#user;
    }
    if (this.#traits && Object.keys(this.#traits).length > 0) {
      tags.traits = JSON.stringify(this.#traits);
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
          this.#handleRequest(from, data);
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
              data: this.#storageProvider(),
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
