import { default as request } from './request';

export type ApiRole = 'admin' | 'developer' | 'viewer';
export type ApiScope = 'read' | 'control' | 'symbols' | 'admin';

export interface ApiTokenMeta {
  id: string;
  name: string;
  role: ApiRole;
  scopes: ApiScope[];
  prefix: string;
  createdAt: number;
  lastUsedAt?: number;
  expiresAt?: number;
}

export interface AuditEntry {
  id: string;
  time: number;
  actor: string;
  role: string;
  action: string;
  target?: string;
  detail?: string;
}

export const getTokens = async () =>
  (
    await request.get<I.Response<{ tokens: ApiTokenMeta[]; editable: boolean }>>(
      '/tokens',
    )
  ).data;

export const createToken = async (data: {
  name: string;
  role: ApiRole;
  scopes: ApiScope[];
  expiresInDays?: number;
}) =>
  (
    await request.post<I.Response<{ meta: ApiTokenMeta; token: string }>>(
      '/tokens',
      { data },
    )
  ).data;

export const revokeToken = async (id: string) =>
  (
    await request.delete<I.Response<{ deleted: boolean }>>(
      `/tokens/${encodeURIComponent(id)}`,
    )
  ).data;

export const getAuditEntries = async () =>
  (await request.get<I.Response<{ entries: AuditEntry[] }>>('/audit')).data;
