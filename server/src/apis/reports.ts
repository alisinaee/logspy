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
}

export interface ReportSummary {
  enabled: { errors: boolean; requests: boolean };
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

export const setIssueStatus = async (ids: string[], status: IssueStatus) =>
  (
    await request.post<I.Response<{ changed: number }>>(
      '/reports/issues/status',
      { data: { ids, status } },
    )
  ).data;

export const deleteIssues = async (ids: string[]) =>
  (
    await request.delete<I.Response<{ deleted: number }>>('/reports/issues', {
      data: { ids },
    })
  ).data;
