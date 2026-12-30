import type { LogSpyPattern } from './patterns.ts';

export type LogSpyLevel = 'debug' | 'log' | 'info' | 'warn' | 'error';

export type LogSpyOs =
  | 'android'
  | 'ios'
  | 'ipados'
  | 'macos'
  | 'windows'
  | 'linux'
  | 'web';

export type LogSpySdkId = 'logspy-js' | 'logspy-rn';

export interface LogSpyConfig {
  enabled: boolean;
  server: string;
  project?: string;
  ssl?: boolean;
  secret?: string;
  ingestKey?: string;
  title?: string;
  os?: LogSpyOs;
  osVersion?: string;
  sdk?: LogSpySdkId;
  tracking?: 'always' | 'on-demand';
  remoteControl?: boolean;
  redactHeaders?: string[];
  redactBodyKeys?: string[];
  redactQueryParams?: string[];
  /** Kinds of secrets found by their shape in any text. */
  redactPatterns?: LogSpyPattern[];
  /** Of a longer text body only the start is sent. */
  maxBodyBytes?: number;
}

export interface Envelope<T = unknown> {
  type: string;
  content: T;
}

export interface WireMessage {
  role: 'client' | 'debugger';
  type: string;
  data: Record<string, unknown>;
}

export interface RoomTags {
  title: string;
  name: string;
  group: string;
  tracking?: 'on' | 'off';
  recording?: string;
  user?: string;
  traits?: string;
  actions?: string;
}

export interface ClientInfo {
  sdk: LogSpySdkId | 'logspy' | 'logspy-swift' | 'logspy-android';
  isDevTools: boolean;
  ua: string;
  plugins: string[];
}

export interface Atom {
  id: string;
  type:
    | 'null'
    | 'boolean'
    | 'number'
    | 'bigint'
    | 'string'
    | 'error'
    | 'atom'
    | 'undefined';
  value: unknown;
  __atomId?: string;
}

export interface BodyCut {
  kept: number;
  total: number;
}

export interface RequestItem {
  id: string;
  method: string;
  url: string;
  requestType: 'fetch' | 'xhr' | 'websocket';
  requestHeader: Array<[string, string]> | null;
  requestPayload: unknown;
  postData: string | null;
  withCredentials: boolean;
  status: number;
  statusText: string;
  readyState: number;
  response: unknown;
  responseReason: string | null;
  responseType: string;
  responseHeader: Array<[string, string]> | null;
  startTime: number;
  endTime: number;
  costTime: number;
  lastEventId?: number;
  requestTruncated?: BodyCut;
  responseTruncated?: BodyCut;
}

export interface ConnectionRef {
  name?: string;
  address?: string;
  userId?: string;
}

export function randomId(length = 11): string {
  const chars = '0123456789abcdefghijklmnopqrstuvwxyz';
  let out = '';
  for (let i = 0; i < length; i += 1) {
    out += chars[Math.floor(Math.random() * chars.length)];
  }
  return out;
}

function stripTrailingSlashes(value: string): string {
  let end = value.length;
  while (end > 0 && value.charCodeAt(end - 1) === 47) end -= 1;
  return end === value.length ? value : value.slice(0, end);
}

export function normalizeServerAddress(
  server: string,
  ssl?: boolean,
): { api: string; secure: boolean } {
  const trimmed = stripTrailingSlashes(server.trim());
  if (trimmed.startsWith('https://')) {
    return { api: trimmed.slice('https://'.length), secure: ssl ?? true };
  }
  if (trimmed.startsWith('http://')) {
    return { api: trimmed.slice('http://'.length), secure: ssl ?? false };
  }
  return { api: trimmed, secure: ssl ?? false };
}

export function formatDeviceName(
  os: LogSpyOs = 'web',
  osVersion = '0',
  version = '0.0.0',
  sdk: LogSpySdkId = 'logspy-js',
): string {
  const cleanVersion = osVersion.trim() || '0';
  return `${os}/${cleanVersion} ${sdk}/${version}`;
}

export function buildRoomCreateUrl(params: {
  server: string;
  ssl?: boolean;
  deviceName: string;
  project: string;
  title: string;
}): string {
  const { api, secure } = normalizeServerAddress(params.server, params.ssl);
  const scheme = secure ? 'https' : 'http';
  const query = new URLSearchParams({
    name: params.deviceName,
    group: params.project,
    title: params.title,
  });
  return `${scheme}://${api}/api/v1/room/create?${query.toString()}`;
}

export function buildJoinWsUrl(params: {
  server: string;
  ssl?: boolean;
  address: string;
  clientId: string;
  secret?: string;
}): string {
  const { api, secure } = normalizeServerAddress(params.server, params.ssl);
  const scheme = secure ? 'wss' : 'ws';
  const secret = params.secret ?? '';
  const useSecret = secret.length > 0;
  const query = new URLSearchParams({
    address: params.address,
    name: `client:${params.clientId}`,
    userId: 'Client',
    forceCreate: 'true',
    useSecret: String(useSecret),
    secret,
  });
  return `${scheme}://${api}/api/v1/ws/room/join?${query.toString()}`;
}

export function formatRouteMarker(params: {
  operation: 'push' | 'pop' | 'replace' | 'remove';
  kind: 'page' | 'dialog' | 'sheet';
  name: string;
  address: string;
  timeMs?: number;
}): string {
  const ts = params.timeMs ?? Date.now();
  return [
    '[ROUTE]',
    params.operation,
    params.kind,
    params.name,
    params.address,
    '',
    String(ts),
  ].join('\x1f');
}
