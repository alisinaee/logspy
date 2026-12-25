import { formatDateTime } from '@/utils/clock';
import { useSocketMessageStore } from '@/store/socket-message';
import { redactSecrets } from '@/utils/log-format.js';
import { buildRouteTrace } from '@/utils/route-trace.js';

type JsonValue =
  | null
  | boolean
  | number
  | string
  | JsonValue[]
  | { [key: string]: JsonValue };

const SECRET_HEADER_NAMES = new Set([
  'authorization',
  'proxy-authorization',
  'cookie',
  'set-cookie',
]);

export const isSecretHeaderName = (name: unknown): boolean =>
  typeof name === 'string' &&
  SECRET_HEADER_NAMES.has(name.trim().toLowerCase());

const normalizeValue = (
  value: unknown,
  ancestors = new Set<unknown>(),
): any => {
  if (value === null) return null;

  const valueType = typeof value;
  if (valueType === 'string' || valueType === 'boolean') return value;
  if (valueType === 'number')
    return Number.isFinite(value as number) ? value : null;
  if (valueType === 'bigint') return (value as bigint).toString();
  if (valueType === 'undefined' || valueType === 'function') return undefined;
  if (valueType === 'symbol') return (value as symbol).toString();

  if (value instanceof Error) {
    return {
      name: value.name,
      message: value.message,
      stack: value.stack,
    };
  }

  if (ancestors.has(value)) return '[Circular]';
  ancestors.add(value);

  let normalized: JsonValue;
  if (Array.isArray(value)) {
    normalized = value.map((item) => {
      const result = normalizeValue(item, ancestors);
      return result === undefined ? null : result;
    });
  } else if (value instanceof Map) {
    normalized = Object.fromEntries(
      Array.from(value.entries()).map(([key, item]) => [
        String(key),
        normalizeValue(item, ancestors),
      ]),
    );
  } else if (value instanceof Set) {
    normalized = Array.from(value).map((item) => {
      const result = normalizeValue(item, ancestors);
      return result === undefined ? null : result;
    });
  } else if (value instanceof Date) {
    normalized = formatDateTime(value);
  } else {
    const record = value as Record<string, unknown>;
    normalized = Object.entries(record).reduce<Record<string, JsonValue>>(
      (result, [key, item]) => {
        const normalizedItem = normalizeValue(item, ancestors);
        if (normalizedItem !== undefined) result[key] = normalizedItem;
        return result;
      },
      {},
    );
  }

  ancestors.delete(value);
  return normalized;
};

export const normalizeForExport = (value: unknown) =>
  redactSecrets(normalizeValue(value));

const partText = (value: unknown) => {
  if (typeof value === 'string') return value;
  if (typeof value === 'number' || typeof value === 'boolean')
    return String(value);
  return '';
};

export const consoleLineText = (item: {
  logs?: { value?: unknown }[];
  message?: unknown;
}) => {
  const fromLogs =
    item.logs?.map((log) => partText(log?.value)).join(' ') || '';
  const raw = fromLogs.trim()
    ? fromLogs
    : typeof item.message === 'string'
    ? item.message
    : '';
  return raw.replace(/\u001b\[[0-9;]*[a-zA-Z]/g, '').trim();
};

export const routesFromConsole = (
  consoleMsg: {
    id?: string;
    time?: number;
    url?: string;
    logs?: { value?: unknown }[];
    message?: unknown;
  }[],
) =>
  buildRouteTrace(
    consoleMsg.map((item, index) => ({
      id: item.id,
      index,
      time: item.time || 0,
      url: typeof item.url === 'string' ? item.url : '',
      text: consoleLineText(item),
    })),
  );

export const ensurePageSnapshot = async (timeoutMs = 2000) => {
  const store = useSocketMessageStore.getState();
  if (store.pageMsg?.location || !store.socket) return;
  store.refresh('page');
  const start = Date.now();
  while (Date.now() - start < timeoutMs) {
    await new Promise((r) => {
      setTimeout(r, 50);
    });
    if (useSocketMessageStore.getState().pageMsg?.location) return;
  }
};

export const createDeviceSessionSnapshot = (deviceId: string) => {
  const state = useSocketMessageStore.getState();
  return {
    exportedAt: formatDateTime(new Date()),
    deviceId: deviceId || 'unknown',
    clientInfo: state.clientInfo,
    console: state.consoleMsg,
    network: state.networkMsg,
    routes: routesFromConsole(state.consoleMsg),
    page: state.pageMsg,
    storage: state.storageMsg,
    system: state.systemMsg,
    database: state.databaseMsg,
    connections: state.connectMsg,
  };
};

export const serializeDeviceSession = (deviceId: string) =>
  JSON.stringify(
    normalizeForExport(createDeviceSessionSnapshot(deviceId)),
    null,
    2,
  );

const cleanNamePart = (value: string | undefined, fallback: string) =>
  (value || fallback).replace(/[^a-z0-9]+/gi, '-').replace(/^-|-$/g, '') ||
  fallback;

export const suggestDeviceLogName = (deviceId: string, section = 'all') => {
  const info = useSocketMessageStore.getState().clientInfo;
  const stamp = formatDateTime(new Date())
    .replace(/[^0-9]+/g, '-')
    .replace(/^-|-$/g, '');
  const shortId = (deviceId || 'device').split('.')[0].slice(0, 8);
  return (
    [
      'logspy',
      cleanNamePart(section, 'all'),
      'device',
      cleanNamePart(shortId, 'device'),
      cleanNamePart(info?.os?.name, 'os'),
      cleanNamePart(info?.browser?.name, 'browser'),
      stamp,
    ].join('_') + '.json'
  );
};

export const downloadDeviceSession = async (
  deviceId: string,
  fileName?: string,
) => {
  await ensurePageSnapshot();
  const json = serializeDeviceSession(deviceId);
  const blob = new Blob([json], { type: 'application/json' });
  const url = URL.createObjectURL(blob);
  const anchor = document.createElement('a');
  const safeName = (fileName || suggestDeviceLogName(deviceId)).trim();

  anchor.href = url;
  anchor.download = safeName.endsWith('.json') ? safeName : safeName + '.json';
  anchor.style.display = 'none';
  document.body.appendChild(anchor);
  anchor.click();
  anchor.remove();
  URL.revokeObjectURL(url);
};
