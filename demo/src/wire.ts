/**
 * How the demo pages talk to the in-browser relay: they watch every frame on
 * its BroadcastChannel, and send panel commands over a short-lived second
 * panel connection, as the real server allows.
 */
import '../relay/relay';

const HOST = 'relay.logspy.demo';

export const api = (path: string): string => `${location.protocol}//${HOST}/api/v1${path}`;

export const socketUrl = (query: Record<string, string>): string =>
  `${location.protocol === 'https:' ? 'wss' : 'ws'}://${HOST}/api/v1/ws/room/join?${new URLSearchParams(query)}`;

export const shortId = (): string => Math.random().toString(36).slice(2, 13).padEnd(11, '0');

export interface Atom {
  id: string;
  type: string;
  value: unknown;
  __atomId?: string;
}

/** A `{role, type, data}` message, as devices and the panel send it. */
export interface Message {
  role?: string;
  type: string;
  data: any;
}

export type WireEvent =
  | { kind: 'device'; room: string; msg: Message }
  | { kind: 'request'; room: string; msg: Message }
  | { kind: 'panel-join' | 'panel-leave'; room: string; connection: string }
  | { kind: 'upload' | 'download'; fileId: string; tags: Record<string, string> };

/** Calls `listener` for everything that crosses the relay. */
export function tap(listener: (e: WireEvent) => void): void {
  const channel = new BroadcastChannel('logspy-relay');
  channel.onmessage = ({ data: env }) => {
    if (!env) return;
    if (env.k === 'rest') {
      listener({ kind: env.op, fileId: env.fileId, tags: env.tags });
      return;
    }
    if (env.k !== 'room' && env.k !== 'to') return;
    let frame: { type: string; content: any };
    try {
      frame = JSON.parse(env.frame);
    } catch {
      return;
    }
    const { type, content } = frame;
    if (type === 'join' || type === 'leave') {
      const c = content?.connection;
      if (c?.userId === 'Debugger' && !String(c.name).startsWith('demo:')) {
        listener({ kind: `panel-${type}`, room: env.room, connection: c.address });
      }
      return;
    }
    const msg = content?.data as Message | undefined;
    if (!msg?.type) return;
    listener({ kind: msg.role === 'client' ? 'device' : 'request', room: env.room, msg });
  };
}

export function roomTags(room: string): Record<string, string> {
  try {
    const entry = JSON.parse(localStorage.getItem(`logspy-relay:room:${room}`) ?? 'null');
    return entry?.info?.tags ?? {};
  } catch {
    return {};
  }
}

export interface Reply {
  ok: boolean;
  text: string;
}

/**
 * Joins the room as a second panel, sends one request and leaves. Resolves
 * with the device's answer, or null when none came.
 */
export function ask(room: string, type: string, data: unknown): Promise<Reply | null> {
  return new Promise((resolve) => {
    const ws = new WebSocket(socketUrl({ address: room, name: `demo:${shortId()}`, userId: 'Debugger' }));
    let self: unknown = null;
    const finish = (reply: Reply | null) => {
      clearTimeout(timer);
      ws.close();
      resolve(reply);
    };
    const timer = setTimeout(() => finish(null), 4000);
    ws.onmessage = (e) => {
      const { type: kind, content } = JSON.parse(String(e.data));
      if (kind === 'connect') {
        self = content.selfConnection;
        // The newest connection is last.
        const device = content.roomConnections.filter((c: { userId: string }) => c.userId === 'Client').pop();
        if (!device) return finish(null);
        ws.send(JSON.stringify({ type: 'message', content: { data: { type, data }, from: self, to: device } }));
      } else if (kind === 'message') {
        const msg = content.data as Message;
        if (msg.type === 'console') {
          const text = (msg.data.logs as Atom[]).map((a) => String(a.value)).join(' ');
          finish({ ok: msg.data.logType === 'info', text });
        } else if (msg.type !== 'client-info') {
          finish({ ok: true, text: '' });
        }
      } else if (kind === 'error') {
        finish(null);
      }
    };
  });
}

export const command = (room: string, text: string): Promise<Reply | null> => ask(room, 'debug', text);

export const panelUrl = (room: string, tab = ''): string => {
  const a = encodeURIComponent(room);
  return `panel/?room=${a}#/devtools?address=${a}${tab ? `#${tab}` : ''}`;
};

/** Shows a device in the panel frame without reloading it when it is already there. */
export function showInPanel(frame: HTMLIFrameElement, room: string, tab = ''): void {
  const a = encodeURIComponent(room);
  let hash = '';
  try {
    hash = frame.contentWindow?.location.hash ?? '';
  } catch {
    hash = '';
  }
  if (hash.startsWith(`#/devtools?address=${a}`)) {
    if (tab) frame.contentWindow!.location.hash = `#/devtools?address=${a}#${tab}`;
  } else {
    frame.src = panelUrl(room, tab);
  }
}

export async function copyText(text: string, button: HTMLElement): Promise<void> {
  let ok = true;
  try {
    await navigator.clipboard.writeText(text);
  } catch {
    ok = false;
  }
  button.textContent = ok ? 'Copied' : 'Press Ctrl+C';
  button.dataset.copied = String(ok);
  setTimeout(() => {
    button.textContent = 'Copy';
    delete button.dataset.copied;
  }, 1600);
}
