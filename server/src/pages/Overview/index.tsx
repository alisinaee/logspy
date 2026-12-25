import { useRequest } from 'ahooks';
import { Link, useSearchParams } from 'react-router-dom';
import { useTranslation } from 'react-i18next';
import { PageHeader } from '@/components/PageHeader';
import { BarList } from '@/components/charts/BarList';
import { StackedBars } from '@/components/charts/StackedBars';
import { Skeleton } from '@/components/ui/skeleton';
import { getReportSummary, ReportRange, ReportSummary } from '@/apis/reports';
import { hasClient, useRooms } from '../Layouts/useRooms';
import { changeText, readFilters, writeFilters } from '../Issues/issues-model';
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

const Figure = ({
  label,
  value,
  note,
}: {
  label: string;
  value?: number;
  note?: string;
}) => (
  <div className="min-w-0 rounded-lg border border-border/40 bg-card p-3">
    <dt className="text-xs text-muted-foreground">{label}</dt>
    <dd className="mt-1 text-2xl font-semibold">
      {value === undefined ? '–' : value.toLocaleString('en-US')}
    </dd>
    {note && <dd className="mt-1 text-xs text-muted-foreground">{note}</dd>}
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
    <section aria-label={title} className="min-w-0">
      <div className="mb-1 flex items-center justify-between gap-2">
        <h2 className="text-sm font-semibold">{title}</h2>
        <Link
          to={`/issues${search}`}
          className="flex min-h-11 items-center text-sm text-primary-text hover:underline md:min-h-8"
        >
          {t('reports.overview.all-issues', 'All issues')}
        </Link>
      </div>
      {data.topIssues.length === 0 ? (
        <p className="text-sm text-muted-foreground">
          {t('reports.overview.nothing-open', 'No open issues in this range.')}
        </p>
      ) : (
        <ul className="divide-y divide-border/40">
          {data.topIssues.map((issue) => (
            <li key={issue.id}>
              <Link
                to={`/issues/${issue.id}${search}`}
                className="flex gap-3 rounded-sm py-2.5 outline-none hover:bg-muted/40 focus-visible:ring-2 focus-visible:ring-ring"
              >
                <div className="min-w-0 flex-1">
                  <div
                    dir="auto"
                    className="line-clamp-2 text-sm font-medium break-words"
                  >
                    {issue.title}
                  </div>
                  <div className="mt-1 flex flex-wrap items-center gap-x-2 gap-y-1 text-xs text-muted-foreground">
                    <IssueLabels issue={issue} />
                    <span dir="auto" className="truncate">
                      {issue.project}
                    </span>
                    <When time={issue.lastSeen} />
                  </div>
                </div>
                <div className="shrink-0 text-right text-sm tabular-nums">
                  {issue.count}
                  <div className="text-xs text-muted-foreground">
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
        <Skeleton key={i} className="h-24" />
      ))}
    </div>
    <Skeleton className="h-56" />
    <Skeleton className="h-48" />
  </div>
);

const TEST_ERROR = "throw StateError('LOGSPY test error');";

const NothingYet = () => {
  const { t } = useTranslation();
  return (
    <section className="rounded-lg border border-border/40 bg-card p-4">
      <h2 className="text-sm font-semibold">
        {t('reports.empty.title', 'No problems reported yet')}
      </h2>
      <p className="mt-1 max-w-prose text-sm text-muted-foreground">
        {t(
          'reports.empty.how',
          'To send a test error, run this from a button in your app and wait a few seconds:',
        )}
      </p>
      <pre className="mt-2 overflow-x-auto rounded-md bg-background p-2 text-xs">
        {TEST_ERROR}
      </pre>
      <p className="mt-2 text-sm text-muted-foreground">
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
  const [params, setParams] = useSearchParams();
  const filters = readFilters(params);
  const project = filters.project;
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

  const set = (patch: Record<string, string>) =>
    setParams(writeFilters(params, patch), { replace: true });
  const search = params.toString() ? `?${params.toString()}` : '';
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
            note={changeText(totals.events, previous.events, range)}
          />
          <Figure
            label={String(t('reports.figure.new', 'New issues'))}
            value={totals.newIssues}
            note={changeText(totals.newIssues, previous.newIssues, range)}
          />
          <Figure
            label={String(t('reports.figure.devices', 'Affected devices'))}
            value={totals.devices}
            note={changeText(totals.devices, previous.devices, range)}
          />
          <Figure
            label={String(t('reports.figure.live', 'Live devices now'))}
            value={live?.length}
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
              color: '#8b5cf6',
            },
            {
              key: 'requests',
              label: String(t('reports.chart.requests', 'Failed requests')),
              color: '#0891b2',
            },
          ]}
        />
        <div className="grid gap-6 xl:grid-cols-3">
          <div className="min-w-0 xl:col-span-2">
            <TopIssues data={data} search={search} />
          </div>
          <div className="flex min-w-0 flex-col gap-6">
            <BarList
              title={String(t('reports.versions', 'App versions'))}
              items={data.versions}
            />
            <BarList
              title={String(t('reports.systems', 'Systems'))}
              items={data.systems}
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
          className={`flex max-w-[96rem] flex-col gap-6 p-4 ${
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
