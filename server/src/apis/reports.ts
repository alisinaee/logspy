import { default as request } from './request';

export type ReportRange = '24h' | '7d' | '30d';
export type IssueKind = 'error' | 'request';
export type IssueStatus = 'open' | 'resolved' | 'ignored';
export type IssueSort = 'last' | 'first' | 'count' | 'devices';

export interface Named {
  name: string;
  count: number;
}

export interface Issue {
  id: string;
  project: string;
  kind: IssueKind;
  title: string;
  culprit: string;
  message: string;
  status: IssueStatus;
  regressed: boolean;
  firstSeen: number;
  lastSeen: number;
  count: number;
  devices: number;
  lastVersion: string;
  resolvedVersion?: string;
  screenshots?: number;
  spark: number[];
  /** Set by the demo relay only. */
  sample?: boolean;
}

export interface ReportCrumb {
  time: number;
  kind: 'log' | 'route' | 'request' | 'error';
  level: 'info' | 'warn' | 'error';
  text: string;
}

export interface ReportEvent {
  id: string;
  time: number;
  count: number;
  kind: IssueKind;
  source: string;
  type: string;
  message: string;
  stack?: string;
  route?: string;
  request?: {
    method: string;
    url: string;
    status: number;
    statusText?: string;
    durationMs?: number;
  };
  crumbs?: ReportCrumb[];
  project: string;
  app?: { name?: string; version?: string; build?: string };
  device?: { id?: string; name?: string; os?: string; osVersion?: string };
  user?: string;
  sdk?: { name?: string; version?: string };
  tags?: Record<string, string>;
  screenshotId?: string;
}

export interface ReportSummary {
  enabled: { errors: boolean; requests: boolean; autoScreenshot?: boolean };
  range: ReportRange;
  from: number;
  to: number;
  bucketMs: number;
  totals: {
    events: number;
    newIssues: number;
    openIssues: number;
    devices: number;
  };
  previous: { events: number; newIssues: number; devices: number };
  series: Array<{ t: number; errors: number; requests: number }>;
  topIssues: Issue[];
  versions: Named[];
  systems: Named[];
  projects: string[];
}

export interface IssueQuery {
  project?: string;
  status?: IssueStatus | 'all';
  kind?: IssueKind;
  q?: string;
  version?: string;
  os?: string;
  user?: string;
  tag?: string;
  regressed?: boolean;
  range?: ReportRange;
  sort?: IssueSort;
  offset?: number;
  limit?: number;
}

export interface IssueList {
  total: number;
  counts: Record<IssueStatus, number>;
  items: Issue[];
}

export interface IssueDetail {
  issue: Issue;
  firstVersion?: string;
  series: Array<{ t: number; count: number }>;
  versions: Named[];
  systems: Named[];
  deviceNames: Named[];
  tags?: Record<string, Named[]>;
  events: Array<{
    id: string;
    time: number;
    count: number;
    version: string;
    os: string;
    device: string;
    deviceId: string;
    user?: string;
  }>;
  latest: ReportEvent | null;
}

/** Empty values are left out of the address. */
const clean = (params: object) =>
  Object.fromEntries(
    Object.entries(params).filter(([, v]) => v !== '' && v != null),
  );

export const getReportSummary = async (params: {
  project?: string;
  range: ReportRange;
}) =>
  (
    await request.get<I.Response<ReportSummary>>('/reports/summary', {
      params: clean(params),
    })
  ).data;

export const getIssues = async (params: IssueQuery) =>
  (
    await request.get<I.Response<IssueList>>('/reports/issues', {
      params: clean(params),
    })
  ).data;

export const getIssue = async (id: string, range: ReportRange) =>
  (
    await request.get<I.Response<IssueDetail>>(
      `/reports/issues/${encodeURIComponent(id)}`,
      { params: { range } },
    )
  ).data;

export const getIssueEvent = async (id: string, eventId: string) =>
  (
    await request.get<I.Response<ReportEvent>>(
      `/reports/issues/${encodeURIComponent(id)}/events/${encodeURIComponent(
        eventId,
      )}`,
    )
  ).data;

export const setIssueStatus = async (
  ids: string[],
  status: IssueStatus,
  resolvedVersion?: string,
) =>
  (
    await request.post<I.Response<{ changed: number }>>(
      '/reports/issues/status',
      {
        data: resolvedVersion
          ? { ids, status, resolvedVersion }
          : { ids, status },
      },
    )
  ).data;

export interface ReleaseSummary {
  version: string;
  events: number;
  devices: number;
  issues: number;
  openIssues: number;
  newIssues: number;
  regressedIssues: number;
  firstSeen: number;
  lastSeen: number;
  spark: number[];
}

export const getReleases = async (params: {
  project?: string;
  range: ReportRange;
}) =>
  (
    await request.get<
      I.Response<{
        range: ReportRange;
        project: string;
        releases: ReleaseSummary[];
      }>
    >('/reports/releases', { params: clean(params) })
  ).data;

export const mergeIssues = async (primaryId: string, mergeIds: string[]) =>
  (
    await request.post<I.Response<{ primaryId: string; merged: number }>>(
      '/reports/issues/merge',
      { data: { primaryId, mergeIds } },
    )
  ).data;

export interface IssueScreenshot {
  id: string;
  issueId: string;
  eventId?: string;
  source: 'auto' | 'manual' | 'panel' | string;
  caption?: string;
  mimeType: string;
  bytes: number;
  time: number;
  dataUrl?: string;
}

export const getIssueScreenshots = async (id: string) =>
  (
    await request.get<I.Response<IssueScreenshot[]>>(
      `/reports/issues/${encodeURIComponent(id)}/screenshots`,
      { params: { inline: '1' } },
    )
  ).data;

export const uploadIssueScreenshot = async (
  id: string,
  body: { dataUrl: string; source?: string; caption?: string },
) =>
  (
    await request.post<I.Response<IssueScreenshot>>(
      `/reports/issues/${encodeURIComponent(id)}/screenshots`,
      { data: body },
    )
  ).data;

export const deleteIssueScreenshot = async (id: string, shotId: string) =>
  (
    await request.delete<I.Response<{ deleted: boolean }>>(
      `/reports/issues/${encodeURIComponent(
        id,
      )}/screenshots/${encodeURIComponent(shotId)}`,
    )
  ).data;

export const deleteIssues = async (ids: string[]) =>
  (
    await request.delete<I.Response<{ deleted: number }>>('/reports/issues', {
      data: { ids },
    })
  ).data;
