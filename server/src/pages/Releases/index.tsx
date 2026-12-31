import { useMemo } from 'react';
import { useRequest } from 'ahooks';
import { Link, useSearchParams } from 'react-router-dom';
import { ArrowRight, Tag } from 'lucide-react';
import { PageHeader } from '@/components/PageHeader';
import { Sparkline } from '@/components/charts/Sparkline';
import { Badge } from '@/components/ui/badge';
import { Skeleton } from '@/components/ui/skeleton';
import {
  Table,
  TableBody,
  TableCell,
  TableHead,
  TableHeader,
  TableRow,
} from '@/components/ui/table';
import { getReleases, getReportSummary, ReportRange } from '@/apis/reports';
import { useProject } from '@/utils/project-context';
import { readFilters, writeFilters } from '../Issues/issues-model';
import {
  FilterSelect,
  namedOptions,
  POLL,
  RangeSwitch,
  RetryButton,
  State,
  When,
} from '../Issues/shared';

const StatCard = ({ label, value }: { label: string; value: number }) => (
  <div className="rounded-xl border border-border/70 bg-card p-4">
    <dt className="text-[11px] font-medium uppercase tracking-wider text-muted-foreground">
      {label}
    </dt>
    <dd className="mt-2 text-2xl font-semibold tracking-tight tabular-nums">
      {value.toLocaleString('en-US')}
    </dd>
  </div>
);

const Releases = () => {
  const [params, setParams] = useSearchParams();
  const { project: globalProject, setProject: setGlobalProject } = useProject();
  const filters = readFilters(params);
  const project = params.has('project') ? filters.project : globalProject;
  const range = filters.range as ReportRange;

  const req = useRequest(() => getReleases({ project, range }), {
    ...POLL,
    refreshDeps: [project, range],
  });
  const summary = useRequest(() => getReportSummary({ project, range }), {
    refreshDeps: [project, range],
  });

  const releases = useMemo(() => req.data?.releases || [], [req.data]);
  const totals = useMemo(
    () =>
      releases.reduce(
        (acc, r) => ({
          events: acc.events + r.events,
          newIssues: acc.newIssues + r.newIssues,
          regressed: acc.regressed + r.regressedIssues,
        }),
        { events: 0, newIssues: 0, regressed: 0 },
      ),
    [releases],
  );

  const set = (patch: Record<string, string>) => {
    if ('project' in patch) setGlobalProject(patch.project);
    setParams(writeFilters(params, patch), { replace: true });
  };

  const issuesHref = (version: string) => {
    const q = new URLSearchParams();
    if (project) q.set('project', project);
    q.set('range', range);
    q.set('version', version);
    return `/issues?${q.toString()}`;
  };

  return (
    <div className="flex h-full min-h-0 flex-1 flex-col">
      <PageHeader
        title="Releases"
        description="Crash volume, new issues, and device reach grouped by app version."
        actions={
          <>
            <FilterSelect
              label="Project"
              value={project}
              options={namedOptions(
                'All projects',
                summary.data?.projects || [],
                project,
              )}
              onChange={(v) => set({ project: v })}
            />
            <RangeSwitch value={range} onChange={(v) => set({ range: v })} />
          </>
        }
      />

      <div className="min-h-0 flex-1 overflow-y-auto">
        <div className="mx-auto flex max-w-[96rem] flex-col gap-4 p-5">
          {!req.data && req.error ? (
            <State
              error
              title="Could not load releases"
              description={req.error.message}
            >
              <RetryButton onClick={req.refresh} />
            </State>
          ) : !req.data ? (
            <div className="flex flex-col gap-3">
              <div className="grid grid-cols-2 gap-3 lg:grid-cols-4">
                {Array.from({ length: 4 }, (_, i) => (
                  <Skeleton key={i} className="h-24 rounded-xl" />
                ))}
              </div>
              <Skeleton className="h-64 rounded-xl" />
            </div>
          ) : releases.length === 0 ? (
            <div className="rounded-xl border border-border/70 bg-card p-6">
              <State
                title="No releases in this range"
                description="Version-tagged error reports will appear here automatically."
              />
            </div>
          ) : (
            <>
              <dl className="grid grid-cols-2 gap-3 lg:grid-cols-4">
                <StatCard label="Active releases" value={releases.length} />
                <StatCard label="Total events" value={totals.events} />
                <StatCard label="New issues" value={totals.newIssues} />
                <StatCard label="Regressed" value={totals.regressed} />
              </dl>

              <section className="overflow-hidden rounded-xl border border-border/70 bg-card">
                <div className="overflow-x-auto">
                  <Table className="tabular-nums">
                    <TableHeader>
                      <TableRow className="border-border/60 hover:bg-transparent">
                        <TableHead>Version</TableHead>
                        <TableHead className="hidden w-28 md:table-cell">
                          Trend
                        </TableHead>
                        <TableHead className="text-right">Events</TableHead>
                        <TableHead className="text-right">Devices</TableHead>
                        <TableHead className="text-right">New issues</TableHead>
                        <TableHead className="text-right">Open</TableHead>
                        <TableHead>Last seen</TableHead>
                        <TableHead className="w-28 text-right">
                          <span className="sr-only">Action</span>
                        </TableHead>
                      </TableRow>
                    </TableHeader>
                    <TableBody>
                      {releases.map((rel) => (
                        <TableRow
                          key={rel.version}
                          className="border-border/50 hover:bg-muted/40"
                        >
                          <TableCell>
                            <div className="flex items-center gap-2">
                              <Tag className="size-3.5 text-primary-text" />
                              <span className="font-mono text-[13px] font-medium">
                                {rel.version}
                              </span>
                              {rel.regressedIssues > 0 && (
                                <Badge
                                  variant="outline"
                                  className="border-warning/50 text-warning"
                                >
                                  {rel.regressedIssues} regressed
                                </Badge>
                              )}
                            </div>
                          </TableCell>
                          <TableCell className="hidden md:table-cell">
                            <Sparkline values={rel.spark} />
                          </TableCell>
                          <TableCell className="text-right font-medium">
                            {rel.events.toLocaleString('en-US')}
                          </TableCell>
                          <TableCell className="text-right text-muted-foreground">
                            {rel.devices.toLocaleString('en-US')}
                          </TableCell>
                          <TableCell className="text-right">
                            {rel.newIssues > 0 ? (
                              <span className="text-info">
                                {rel.newIssues}
                              </span>
                            ) : (
                              <span className="text-muted-foreground">0</span>
                            )}
                          </TableCell>
                          <TableCell className="text-right">
                            {rel.openIssues}
                          </TableCell>
                          <TableCell className="text-muted-foreground">
                            <When time={rel.lastSeen} />
                          </TableCell>
                          <TableCell className="text-right">
                            <Link
                              to={issuesHref(rel.version)}
                              className="inline-flex items-center gap-1 text-xs font-medium text-primary-text hover:underline"
                            >
                              Issues
                              <ArrowRight className="size-3" />
                            </Link>
                          </TableCell>
                        </TableRow>
                      ))}
                    </TableBody>
                  </Table>
                </div>
              </section>
            </>
          )}
        </div>
      </div>
    </div>
  );
};

export default Releases;
