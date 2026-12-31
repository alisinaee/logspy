import { useRequest } from 'ahooks';
import { Link, useNavigate, useSearchParams } from 'react-router-dom';
import { useTranslation } from 'react-i18next';
import { PageHeader } from '@/components/PageHeader';
import { BarList } from '@/components/charts/BarList';
import { StackedBars } from '@/components/charts/StackedBars';
import { Skeleton } from '@/components/ui/skeleton';
import { getReportSummary, ReportRange, ReportSummary } from '@/apis/reports';
import { useProject } from '@/utils/project-context';
import { cn } from '@/lib/utils';
import { hasClient, useRooms } from '../Layouts/useRooms';
import {
  change,
  changeText,
  readFilters,
  writeFilters,
} from '../Issues/issues-model';
import {
  FilterSelect,
  IssueLabels,
  namedOptions,
  POLL,
  RangeSwitch,
  RetryButton,
  Stale,
  State,
  When,
} from '../Issues/shared';
import { LiveDevices } from './LiveDevices';
import { ReportsOff } from './ReportsOff';

const DeltaPill = ({
  current,
  previous,
  range,
}: {
  current: number;
  previous: number;
  range: ReportRange;
}) => {
  const { direction, percent } = change(current, previous);
  const full = changeText(current, previous, range);
  if (direction === 'same') {
    return (
      <span
        title={full}
        className="inline-flex items-center rounded-md bg-muted px-1.5 py-0.5 text-[11px] font-medium text-muted-foreground tabular-nums"
      >
        0%
      </span>
    );
  }
  const label =
    percent === null
      ? direction === 'up'
        ? '↑ new'
        : '↓ 100%'
      : `${direction === 'up' ? '↑' : '↓'} ${percent}%`;
  return (
    <span
      title={full}
      className={cn(
        'inline-flex items-center rounded-md px-1.5 py-0.5 text-[11px] font-medium tabular-nums',
        direction === 'up'
          ? 'bg-destructive/15 text-destructive'
          : 'bg-success/15 text-success',
      )}
    >
      {label}
    </span>
  );
};

const Figure = ({
  label,
  value,
  previous,
  range,
  live = false,
}: {
  label: string;
  value?: number;
  previous?: number;
  range: ReportRange;
  live?: boolean;
}) => (
  <div className="min-w-0 rounded-xl border border-border/70 bg-card p-4">
    <div className="flex items-center justify-between gap-2">
      <dt className="text-[11px] font-medium uppercase tracking-wider text-muted-foreground">
        {label}
      </dt>
      {live && (
        <span className="relative flex size-2 shrink-0" aria-hidden="true">
          <span
            className={cn(
              'absolute inline-flex size-full rounded-full bg-success opacity-50',
              value ? 'animate-ping' : 'hidden',
            )}
          />
          <span
            className={cn(
              'relative inline-flex size-2 rounded-full',
              value ? 'bg-success' : 'bg-muted-foreground/40',
            )}
          />
        </span>
      )}
    </div>
    <div className="mt-2 flex flex-wrap items-baseline gap-2.5">
      <dd className="text-2xl font-semibold tracking-tight tabular-nums">
        {value === undefined ? '–' : value.toLocaleString('en-US')}
      </dd>
      {value !== undefined && previous !== undefined && (
        <DeltaPill current={value} previous={previous} range={range} />
      )}
    </div>
  </div>
);

const TopIssues = ({
  data,
  search,
}: {
  data: ReportSummary;
  search: string;
}) => {
  const { t } = useTranslation();
  const title = String(t('reports.overview.attention', 'Needs attention'));
  return (
    <section
      aria-label={title}
      className="min-w-0 rounded-xl border border-border/70 bg-card p-4"
    >
      <div className="mb-2 flex items-center justify-between gap-2">
        <h2 className="text-[13px] font-semibold tracking-tight">{title}</h2>
        <Link
          to={`/issues${search}`}
          className="text-xs font-medium text-primary-text hover:underline"
        >
          {t('reports.overview.all-issues', 'All issues')}
        </Link>
      </div>
      {data.topIssues.length === 0 ? (
        <p className="py-4 text-center text-xs text-muted-foreground">
          {t('reports.overview.nothing-open', 'No open issues in this range.')}
        </p>
      ) : (
        <ul className="divide-y divide-border/50">
          {data.topIssues.map((issue) => (
            <li key={issue.id}>
              <Link
                to={`/issues/${issue.id}${search}`}
                className="-mx-2 flex items-start gap-3 rounded-lg px-2 py-2.5 outline-none transition-colors hover:bg-muted/40 focus-visible:ring-2 focus-visible:ring-ring"
              >
                <div className="min-w-0 flex-1">
                  <div
                    dir="auto"
                    className="line-clamp-1 text-[13px] font-medium text-foreground break-words"
                  >
                    {issue.title}
                  </div>
                  <div className="mt-1 flex flex-wrap items-center gap-x-2 gap-y-1 text-xs text-muted-foreground">
                    <IssueLabels issue={issue} />
                    <span dir="auto" className="truncate font-mono text-[11px]">
                      {issue.project}
                    </span>
                    <span aria-hidden="true">·</span>
                    <When time={issue.lastSeen} />
                  </div>
                </div>
                <div className="shrink-0 text-right tabular-nums">
                  <div className="text-[13px] font-semibold text-foreground">
                    {issue.count.toLocaleString('en-US')}
                  </div>
                  <div className="text-[11px] text-muted-foreground">
                    {t('reports.events', 'events')}
                  </div>
                </div>
              </Link>
            </li>
          ))}
        </ul>
      )}
    </section>
  );
};

const Loading = () => (
  <div aria-busy="true" className="flex flex-col gap-4">
    <div className="grid grid-cols-2 gap-3 lg:grid-cols-4">
      {Array.from({ length: 4 }, (_, i) => (
        <Skeleton key={i} className="h-24 rounded-xl" />
      ))}
    </div>
    <Skeleton className="h-56 rounded-xl" />
    <Skeleton className="h-48 rounded-xl" />
  </div>
);

const TEST_ERROR = "throw StateError('LOGSPY test error');";

const NothingYet = () => {
  const { t } = useTranslation();
  return (
    <section className="rounded-xl border border-border/70 bg-card p-5">
      <h2 className="text-sm font-semibold">
        {t('reports.empty.title', 'No problems reported yet')}
      </h2>
      <p className="mt-1 max-w-prose text-xs text-muted-foreground">
        {t(
          'reports.empty.how',
          'To send a test error, run this from a button in your app and wait a few seconds:',
        )}
      </p>
      <pre className="mt-2.5 overflow-x-auto rounded-lg border border-border/60 bg-background p-3 font-mono text-xs">
        {TEST_ERROR}
      </pre>
      <p className="mt-2 text-xs text-muted-foreground">
        {t(
          'reports.empty.version',
          'Apps need a LOGSPY version newer than 1.2.0 to send reports.',
        )}
      </p>
    </section>
  );
};

const Overview = () => {
  const { t } = useTranslation();
  const navigate = useNavigate();
  const [params, setParams] = useSearchParams();
  const { project: globalProject, setProject: setGlobalProject } = useProject();
  const filters = readFilters(params);
  const project = params.has('project') ? filters.project : globalProject;
  const range = filters.range as ReportRange;

  const summary = useRequest(
    async () => ({
      ...(await getReportSummary({ project, range })),
      asked: `${project}|${range}`,
    }),
    { ...POLL, refreshDeps: [project, range] },
  );
  const rooms = useRooms(true);
  const live = rooms.data?.filter(hasClient);
  const data = summary.data;
  const stale = !!data && data.asked !== `${project}|${range}`;

  const set = (patch: Record<string, string>) => {
    if ('project' in patch) setGlobalProject(patch.project);
    setParams(writeFilters(params, patch), { replace: true });
  };
  const search = (() => {
    const q = new URLSearchParams(params);
    if (project) q.set('project', project);
    return q.toString() ? `?${q.toString()}` : '';
  })();
  const jumpToIssues = (extra: Record<string, string>) => {
    const q = new URLSearchParams();
    if (project) q.set('project', project);
    q.set('range', range);
    Object.entries(extra).forEach(([k, v]) => q.set(k, v));
    navigate(`/issues?${q.toString()}`);
  };
  const off = data && !data.enabled.errors && !data.enabled.requests;
  const nothing =
    data &&
    !data.totals.events &&
    !data.totals.openIssues &&
    !data.previous.events;

  const liveDevices = (
    <LiveDevices rooms={live} error={rooms.error} onRetry={rooms.refresh} />
  );

  const body = () => {
    if (!data) {
      if (!summary.error) return <Loading />;
      return (
        <>
          <State
            error
            title={String(
              t('reports.overview.failed', 'Could not load the overview'),
            )}
            description={summary.error.message}
          >
            <RetryButton onClick={summary.refresh} />
          </State>
          {liveDevices}
        </>
      );
    }
    if (off) {
      return (
        <>
          <ReportsOff project={project} onDone={summary.refreshAsync} />
          {liveDevices}
        </>
      );
    }
    if (nothing) {
      return (
        <>
          <NothingYet />
          {liveDevices}
        </>
      );
    }
    const { totals, previous } = data;
    return (
      <>
        <dl className="grid grid-cols-2 gap-3 lg:grid-cols-4">
          <Figure
            label={String(t('reports.figure.events', 'Events'))}
            value={totals.events}
            previous={previous.events}
            range={range}
          />
          <Figure
            label={String(t('reports.figure.new', 'New issues'))}
            value={totals.newIssues}
            previous={previous.newIssues}
            range={range}
          />
          <Figure
            label={String(t('reports.figure.devices', 'Affected devices'))}
            value={totals.devices}
            previous={previous.devices}
            range={range}
          />
          <Figure
            label={String(t('reports.figure.live', 'Live devices now'))}
            value={live?.length}
            range={range}
            live
          />
        </dl>
        <StackedBars
          title={String(t('reports.chart.title', 'Events over time'))}
          range={data.range}
          data={data.series as any}
          series={[
            {
              key: 'errors',
              label: String(t('reports.chart.errors', 'Errors')),
              color: 'var(--chart-1)',
            },
            {
              key: 'requests',
              label: String(t('reports.chart.requests', 'Failed requests')),
              color: 'var(--chart-2)',
            },
          ]}
        />
        <div className="grid gap-4 xl:grid-cols-3">
          <div className="min-w-0 xl:col-span-2">
            <TopIssues data={data} search={search} />
          </div>
          <div className="flex min-w-0 flex-col gap-4">
            <BarList
              card
              title={String(t('reports.versions', 'App versions'))}
              items={data.versions}
              onSelect={(version) => jumpToIssues({ version })}
            />
            <BarList
              card
              title={String(t('reports.systems', 'Systems'))}
              items={data.systems}
              onSelect={(os) => jumpToIssues({ os })}
            />
          </div>
        </div>
        {liveDevices}
      </>
    );
  };

  return (
    <div className="flex h-full min-h-0 flex-1 flex-col">
      <PageHeader
        title={t('nav.overview', 'Overview')}
        actions={
          <>
            <FilterSelect
              label={String(t('reports.filter.project', 'Project'))}
              value={project}
              options={namedOptions(
                String(t('reports.filter.all-projects', 'All projects')),
                data?.projects || [],
                project,
              )}
              onChange={(v) => set({ project: v })}
            />
            <RangeSwitch value={range} onChange={(v) => set({ range: v })} />
          </>
        }
      />
      <div className="relative min-h-0 flex-1 overflow-y-auto">
        <div
          className={`mx-auto flex max-w-[96rem] flex-col gap-4 p-5 ${
            stale ? 'opacity-60' : ''
          }`}
        >
          {data && summary.error && <Stale onRetry={summary.refresh} />}
          {body()}
        </div>
      </div>
    </div>
  );
};

export default Overview;
