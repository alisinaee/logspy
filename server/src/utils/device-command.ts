/**
 * Sends one `/command` to a device and resolves with its `console` reply.
 * Uses the Devtools socket when that device is already open, otherwise a
 * short-lived socket that is closed in every case.
 */
import { useSocketMessageStore } from '@/store/socket-message';
import { roomSocketUrl } from './room-socket';
import { consoleLineText } from './device-session';

export interface DeviceReply {
  text: string;
  level: string;
}

export type DeviceErrorCode = 'timeout' | 'offline' | 'connect' | 'failed';

export class DeviceCommandError extends Error {
  constructor(public code: DeviceErrorCode, detail = '') {
    super(detail || code);
  }
}

const TIMEOUT = 5000;
/** Saving uploads the whole recording before the device replies. */
const SAVE_TIMEOUT = 60000;
/** The device says "still running" after 30 s. */
const RUN_TIMEOUT = 35000;

const timeoutFor = (command: string) => {
  if (command.startsWith('/record save')) return SAVE_TIMEOUT;
  return command.startsWith('/run ') ? RUN_TIMEOUT : TIMEOUT;
};

const parseFrame = (data: unknown): any => {
  try {
    return JSON.parse(String(data));
  } catch (e) {
    return null;
  }
};

/** A `console` entry addressed to us. Broadcasts are ordinary device logs. */
const readReply = (frame: any, self?: string): DeviceReply | null => {
  if (frame?.type !== 'message' || frame.content?.to?.address !== self) {
    return null;
  }
  const data = frame.content?.data;
  if (data?.type !== 'console' || !data.data) return null;
  return {
    text: consoleLineText(data.data),
    level: String(data.data.logType || 'info'),
  };
};

const debugFrame = (command: string, from: unknown, to: unknown) =>
  JSON.stringify({
    type: 'message',
    content: { data: { type: 'debug', data: command }, from, to },
  });

const openDevtoolsSocket = (address: string) => {
  const store = useSocketMessageStore.getState().socket;
  if (
    store?.socket?.readyState !== WebSocket.OPEN ||
    !store.socketConnection ||
    new URL(store.socketUrl).searchParams.get('address') !== address
  ) {
    return null;
  }
  return store;
};

const send = (
  address: string,
  command: string,
  secret: string,
): Promise<DeviceReply> => {
  const timeout = timeoutFor(command);

  return new Promise((resolve, reject) => {
    const store = openDevtoolsSocket(address);
    if (store && !store.clientConnection) {
      reject(new DeviceCommandError('offline'));
      return;
    }
    const ws = store
      ? store.socket!
      : new WebSocket(roomSocketUrl(address, secret));
    let self = store?.socketConnection?.address;
    let done = false;

    const finish = (result: DeviceReply | DeviceCommandError) => {
      if (done) return;
      done = true;
      window.clearTimeout(timer);
      ws.removeEventListener('message', onMessage);
      ws.removeEventListener('close', onClose);
      if (!store) ws.close();
      if (result instanceof DeviceCommandError) reject(result);
      else resolve(result);
    };
    const onMessage = (evt: MessageEvent) => {
      const frame = parseFrame(evt.data);
      if (!store && frame?.type === 'connect') {
        const { selfConnection, roomConnections } = frame.content;
        self = selfConnection.address;
        const client = roomConnections.find((c: any) => c.userId === 'Client');
        if (!client) {
          finish(new DeviceCommandError('offline'));
          return;
        }
        ws.send(debugFrame(command, selfConnection, client));
        return;
      }
      if (!store && frame?.type === 'error') {
        finish(new DeviceCommandError('connect'));
        return;
      }
      const reply = readReply(frame, self);
      if (reply) finish(reply);
    };
    const onClose = () => finish(new DeviceCommandError('connect'));
    const timer = window.setTimeout(
      () => finish(new DeviceCommandError('timeout')),
      timeout,
    );

    ws.addEventListener('message', onMessage);
    ws.addEventListener('close', onClose);
    if (store) {
      ws.send(
        debugFrame(command, store.socketConnection, store.clientConnection),
      );
    }
  });
};

// Replies carry no request id, so one device gets one command at a time.
const queues = new Map<string, Promise<unknown>>();

export const sendDeviceCommand = (
  address: string,
  command: string,
  secret = '',
): Promise<DeviceReply> => {
  const run = () =>
    send(address, command, secret).then((reply) => {
      if (reply.level === 'error') {
        throw new DeviceCommandError('failed', reply.text);
      }
      return reply;
    });
  const next = (queues.get(address) || Promise.resolve()).then(run, run);
  queues.set(address, next);
  return next;
};
