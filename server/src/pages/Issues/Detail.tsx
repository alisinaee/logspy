import { useRequest } from 'ahooks';
import { ReactNode, useState } from 'react';
import {
  Link,
  useNavigate,
  useParams,
  useSearchParams,
} from 'react-router-dom';
import { useTranslation } from 'react-i18next';
import copy from 'copy-to-clipboard';
import {
  ArrowLeft,
  ChevronDown,
  ChevronLeft,
  ChevronRight,
  Copy,
  Ellipsis,
  Trash2,
} from 'lucide-react';
import { PageHeader } from '@/components/PageHeader';
import { BarList } from '@/components/charts/BarList';
import { StackedBars } from '@/components/charts/StackedBars';
import { Button } from '@/components/ui/button';
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from '@/components/ui/dialog';
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuTrigger,
} from '@/components/ui/dropdown-menu';
import { Skeleton } from '@/components/ui/skeleton';
import {
  deleteIssues,
  getIssue,
  getIssueEvent,
  IssueDetail,
  IssueStatus,
  ReportEvent,
  ReportRange,
  setIssueStatus,
} from '@/apis/reports';
import { RequestFailed } from '@/apis/RequestFailed';
import { message } from '@/utils/message';
import { formatAbsolute } from '@/utils/clock';
import { useRooms, hasClient } from '../Layouts/useRooms';
import { DebugButton } from '../RoomList/DebugButton';
import { appText, deviceText, readFilters, toMarkdown } from './issues-model';
import { EventView } from './EventView';
import { IssueNotesCard, IssueTriageCard } from './IssueNotesCard';
import { IssueScreenshotsCard } from './IssueScreenshotsCard';
import { IssueLabels, POLL, RetryButton, Stale, State, When } from './shared';

const Fact = ({ label, children }: { label: string; children: ReactNode }) => (
  <div className="flex justify-between gap-3 py-1">
    <dt className="shrink-0 text-muted-foreground">{label}</dt>
    <dd dir="auto" className="min-w-0 text-right break-words">
      {children}
    </dd>
  </div>
);

const LiveDevice = ({ room }: { room: I.SpyRoom }) => {
  const { t } = useTranslation();
  return (
    <>
      <p className="mb-2 text-sm">
        {t('reports.detail.live', 'Device is live')}
      </p>
      <DebugButton room={room} />
    </>
  );
};

const Side = ({
  data,
  event,
  room,
  onTagSelect,
}: {
  data: IssueDetail;
  event: ReportEvent | null;
  room?: I.SpyRoom;
  onTagSelect?: (key: string, value: string) => void;
}) => {
  const { t } = useTranslation();
  const { issue } = data;
  return (
    <aside className="flex min-w-0 flex-col gap-4">
      <div className="rounded-xl border border-border/70 bg-card p-3.5">
        <dl className="text-xs tabular-nums">
          <Fact label={String(t('reports.figure.events', 'Events'))}>
            {issue.count}
          </Fact>
          <Fact label={String(t('reports.devices', 'Devices'))}>
            {issue.devices}
          </Fact>
          <Fact label={String(t('reports.first-seen', 'First seen'))}>
            <When time={issue.firstSeen} />
          </Fact>
          <Fact label={String(t('reports.last-seen', 'Last seen'))}>
            <When time={issue.lastSeen} />
          </Fact>
          {data.firstVersion && (
            <Fact label={String(t('reports.first-version', 'First version'))}>
              {data.firstVersion}
            </Fact>
          )}
          <Fact label={String(t('reports.last-version', 'Last version'))}>
            {issue.lastVersion || '–'}
          </Fact>
          {issue.resolvedVersion && (
            <Fact label="Resolved in">
              <span className="font-mono">{issue.resolvedVersion}</span>
            </Fact>
          )}
        </dl>
      </div>
      <IssueTriageCard issueId={issue.id} />
      {room && (
        <div className="hidden rounded-xl border border-border/70 bg-card p-3.5 xl:block">
          <LiveDevice room={room} />
        </div>
      )}
      <BarList
        card
        title={String(t('reports.versions', 'App versions'))}
        items={data.versions}
      />
      <BarList
        card
        title={String(t('reports.systems', 'Systems'))}
        items={data.systems}
      />
      <BarList
        card
        title={String(t('reports.detail.device-names', 'Device names'))}
        items={data.deviceNames}
      />
      {data.tags &&
        Object.entries(data.tags).map(([tagKey, items]) => (
          <BarList
            key={tagKey}
            card
            title={`Tag: ${tagKey}`}
            items={items}
            onSelect={
              onTagSelect ? (val) => onTagSelect(tagKey, val) : undefined
            }
          />
        ))}
      {event && (
        <section className="rounded-xl border border-border/70 bg-card p-3.5">
          <h2 className="mb-1.5 text-[13px] font-semibold tracking-tight">
            {t('reports.detail.this-event', 'This event')}
          </h2>
          <dl className="text-xs">
            <Fact label={String(t('reports.detail.time', 'Time'))}>
              {formatAbsolute(event.time)}
            </Fact>
            <Fact label={String(t('reports.detail.device', 'Device'))}>
              {deviceText(event.device) || '–'}
            </Fact>
            <Fact label={String(t('reports.detail.app', 'App'))}>
              {appText(event.app) || '–'}
            </Fact>
            <Fact label={String(t('reports.detail.user', 'User'))}>
              {event.user || '–'}
            </Fact>
            <Fact label={String(t('reports.detail.source', 'Source'))}>
              {event.source}
            </Fact>
            {event.count > 1 && (
              <Fact label={String(t('reports.detail.repeats', 'Repeats'))}>
                {event.count}
              </Fact>
            )}
          </dl>
        </section>
      )}
    </aside>
  );
};

/** The chosen event, held so a refresh never swaps what is being read. */
const useShownEvent = (id: string, data?: IssueDetail) => {
  const [params, setParams] = useSearchParams();
  const [first, setFirst] = useState({ issue: '', event: '' });
  const latest = data?.issue.id === id ? data.latest : null;
  if (latest && first.issue !== id) setFirst({ issue: id, event: latest.id });
  const wanted = params.get('event') || (first.issue === id ? first.event : '');
  const [cache, setCache] = useState<ReportEvent | null>(null);
  if (latest && latest.id === wanted && cache?.id !== wanted) setCache(latest);
  const request = useRequest(() => getIssueEvent(id, wanted), {
    ready: !!wanted && !!latest && latest.id !== wanted && cache?.id !== wanted,
    refreshDeps: [id, wanted],
    onSuccess: setCache,
  });
  const select = (eventId: string) => {
    const next = new URLSearchParams(params);
    next.set('event', eventId);
    setParams(next, { replace: true });
  };
  return {
    wanted,
    event: cache?.id === wanted ? cache : null,
    error: request.error,
    retry: request.refresh,
    select,
  };
};

const Detail = () => {
  const { t } = useTranslation();
  const { id = '' } = useParams();
  const navigate = useNavigate();
  const [params] = useSearchParams();
  const range = readFilters(params).range as ReportRange;
  const issueRequest = useRequest(() => getIssue(id, range), {
    ...POLL,
    refreshDeps: [id, range],
  });
  const data =
    issueRequest.data?.issue.id === id ? issueRequest.data : undefined;
  const shown = useShownEvent(id, data);
  const rooms = useRooms(true);
  const deviceId = shown.event?.device?.id;
  const room = rooms.data?.find((r) => r.address === deviceId && hasClient(r));
  const [busy, setBusy] = useState(false);
  const [confirm, setConfirm] = useState(false);
  const [announcement, setAnnouncement] = useState('');

  const listParams = new URLSearchParams(params);
  listParams.delete('event');
  const back = `/issues${listParams.toString() ? `?${listParams}` : ''}`;
  const backLink = (
    <Link
      to={back}
      className="inline-flex min-h-11 items-center gap-1 text-sm text-muted-foreground hover:text-foreground md:min-h-6"
    >
      <ArrowLeft aria-hidden="true" className="size-4" />
      {t('nav.issues', 'Issues')}
    </Link>
  );

  const error = issueRequest.error;
  const missing = error instanceof RequestFailed && error.statusCode === 404;

  if (missing || !data) {
    let state = (
      <div aria-busy="true" className="flex flex-col gap-4 p-4">
        <Skeleton className="h-8 w-2/3" />
        <Skeleton className="h-24" />
        <Skeleton className="h-48" />
      </div>
    );
    if (missing) {
      state = (
        <State
          title={String(t('reports.detail.missing', 'Issue not found'))}
          description={String(
            t(
              'reports.detail.missing-hint',
              'It was deleted, or it is older than what the server keeps.',
            ),
          )}
        />
      );
    } else if (error) {
      state = (
        <State
          error
          title={String(t('reports.detail.failed', 'Could not load the issue'))}
          description={error.message}
        >
          <RetryButton onClick={issueRequest.refresh} />
        </State>
      );
    }
    return (
      <div className="relative h-full overflow-y-auto">
        <div className="px-4 pt-2">{backLink}</div>
        {state}
      </div>
    );
  }

  const { issue, events } = data;
  const { event } = shown;
  const index = events.findIndex((e) => e.id === shown.wanted);

  const changeStatus = async (
    status: IssueStatus,
    done: string,
    resolvedVersion?: string,
  ) => {
    setBusy(true);
    try {
      await setIssueStatus([id], status, resolvedVersion);
      await issueRequest.refreshAsync();
      setAnnouncement(done);
      message.success(done);
    } catch (e: any) {
      message.error(
        e?.message || String(t('reports.bulk.failed', 'That did not work')),
      );
    } finally {
      setBusy(false);
    }
  };

  const remove = async () => {
    setBusy(true);
    try {
      await deleteIssues([id]);
      message.success(String(t('reports.detail.deleted', 'Issue deleted')));
      navigate(back, { replace: true });
    } catch (e: any) {
      message.error(
        e?.message || String(t('reports.bulk.failed', 'That did not work')),
      );
      setBusy(false);
    }
  };

  const action = (status: IssueStatus, label: string, done: string) => (
    <Button
      variant={status === 'resolved' ? 'default' : 'outline'}
      className="h-11 md:h-8"
      disabled={busy}
      onClick={() => changeStatus(status, done)}
    >
      {label}
    </Button>
  );

  const pager = (to: number, label: string, icon: ReactNode) => (
    <Button
      variant="outline"
      className="h-11 md:h-8"
      disabled={to < 0 || to >= events.length}
      onClick={() => shown.select(events[to].id)}
    >
      {to > index && icon}
      {label}
      {to <= index && icon}
    </Button>
  );

  const eventArea = () => {
    if (event) return <EventView event={event} />;
    if (shown.error) {
      return (
        <State
          error
          title={String(
            t('reports.detail.event-failed', 'Could not load this event'),
          )}
          description={shown.error.message}
        >
          <RetryButton onClick={shown.retry} />
        </State>
      );
    }
    if (!data.latest) {
      return (
        <State
          title={String(t('reports.detail.no-event', 'No stored event'))}
          description={String(
            t(
              'reports.detail.pruned',
              'The counts are kept, but the events were removed.',
            ),
          )}
        />
      );
    }
    return <Skeleton className="h-64" />;
  };

  return (
    <div className="flex h-full min-h-0 flex-1 flex-col">
      <div className="relative min-h-0 flex-1 overflow-y-auto">
        <div className="px-4 pt-2">{backLink}</div>
        <PageHeader
          title={
            <span dir="auto" className="line-clamp-3 [overflow-wrap:anywhere]">
              {issue.title}
            </span>
          }
          badge={<IssueLabels issue={issue} />}
          description={
            <span className="break-all">
              {[issue.project, issue.culprit].filter(Boolean).join(' · ')}
            </span>
          }
          actions={
            <>
              {issue.status !== 'open' &&
                action(
                  'open',
                  String(t('reports.action.reopen', 'Reopen')),
                  String(t('reports.detail.reopened', 'Issue reopened')),
                )}
              {issue.status === 'open' && (
                <div className="inline-flex items-center">
                  <Button
                    className="h-11 rounded-r-none md:h-8"
                    disabled={busy}
                    onClick={() =>
                      changeStatus(
                        'resolved',
                        String(t('reports.detail.resolved', 'Issue resolved')),
                      )
                    }
                  >
                    {t('reports.action.resolve', 'Resolve')}
                  </Button>
                  <DropdownMenu>
                    <DropdownMenuTrigger
                      render={
                        <Button
                          className="h-11 rounded-l-none border-l border-primary-foreground/20 px-1.5 md:h-8"
                          disabled={busy}
                          aria-label="Resolve options"
                        />
                      }
                    >
                      <ChevronDown className="size-3.5" />
                    </DropdownMenuTrigger>
                    <DropdownMenuContent align="end" className="w-auto">
                      <DropdownMenuItem
                        className="min-h-10 md:min-h-8"
                        onClick={() =>
                          changeStatus(
                            'resolved',
                            `Resolved in ${issue.lastVersion || 'current version'}`,
                            'current',
                          )
                        }
                      >
                        Resolve in {issue.lastVersion || 'current version'}
                      </DropdownMenuItem>
                    </DropdownMenuContent>
                  </DropdownMenu>
                </div>
              )}
              {issue.status === 'open' &&
                action(
                  'ignored',
                  String(t('reports.action.ignore', 'Ignore')),
                  String(t('reports.detail.ignored', 'Issue ignored')),
                )}
              <Button
                variant="outline"
                className="h-11 md:h-8"
                onClick={() => {
                  if (
                    copy(toMarkdown(issue, event), { format: 'text/plain' })
                  ) {
                    message.success(String(t('common.copied', 'Copied')));
                  }
                }}
              >
                <Copy />
                {t('common.copy', 'Copy')}
              </Button>
              <DropdownMenu>
                <DropdownMenuTrigger
                  render={
                    <Button variant="ghost" className="size-11 md:size-8" />
                  }
                  aria-label={String(t('devtool.more-actions', 'More actions'))}
                >
                  <Ellipsis />
                </DropdownMenuTrigger>
                <DropdownMenuContent align="end" className="w-auto">
                  <DropdownMenuItem
                    className="min-h-11 md:min-h-8"
                    onClick={() => {
                      const md = `# ${issue.title}\n\n${toMarkdown(issue, event)}`;
                      if (copy(md, { format: 'text/plain' })) {
                        message.success('Copied as GitHub issue Markdown');
                      }
                    }}
                  >
                    <Copy />
                    Copy as GitHub issue
                  </DropdownMenuItem>
                  <DropdownMenuItem
                    variant="destructive"
                    className="min-h-11 md:min-h-8"
                    onClick={() => setConfirm(true)}
                  >
                    <Trash2 />
                    {t('common.delete', 'Delete')}
                  </DropdownMenuItem>
                </DropdownMenuContent>
              </DropdownMenu>
            </>
          }
        />
        <div role="status" className="sr-only">
          {announcement}
        </div>
        <div className="grid max-w-[96rem] gap-6 p-4 xl:grid-cols-[minmax(0,1fr)_18rem]">
          <div className="flex min-w-0 flex-col gap-6">
            {error && <Stale onRetry={issueRequest.refresh} />}
            {room && (
              <div className="max-w-sm xl:hidden">
                <LiveDevice room={room} />
              </div>
            )}
            {data.series.length > 0 && (
              <StackedBars
                compact
                title={String(t('reports.chart.title', 'Events over time'))}
                range={range}
                data={data.series as any}
                series={[
                  {
                    key: 'count',
                    label: String(t('reports.figure.events', 'Events')),
                    color:
                      issue.kind === 'error'
                        ? 'var(--chart-1)'
                        : 'var(--chart-2)',
                  },
                ]}
              />
            )}
            {events.length > 1 && (
              <div className="flex flex-wrap items-center gap-2">
                {pager(
                  index < 0 ? 0 : index + 1,
                  String(t('reports.detail.older', 'Older')),
                  <ChevronLeft />,
                )}
                {pager(
                  index - 1,
                  String(t('reports.detail.newer', 'Newer')),
                  <ChevronRight />,
                )}
                <span className="text-xs text-muted-foreground tabular-nums">
                  {index >= 0 &&
                    t(
                      'reports.detail.position',
                      'Event {{n}} of {{total}} stored',
                      {
                        n: events.length - index,
                        total: events.length,
                      },
                    )}
                </span>
              </div>
            )}
            {eventArea()}
            <IssueScreenshotsCard
              issueId={issue.id}
              room={room}
              onChanged={() => void issueRequest.refresh()}
            />
            <IssueNotesCard issueId={issue.id} />
          </div>
          <Side
            data={data}
            event={event}
            room={room}
            onTagSelect={(k, v) =>
              navigate(
                `/issues?q=${encodeURIComponent(`tag:${k}:${v}`)}&range=${range}`,
              )
            }
          />
        </div>
      </div>

      <Dialog open={confirm} onOpenChange={(open) => !busy && setConfirm(open)}>
        <DialogContent>
          <DialogHeader>
            <DialogTitle>
              {t('reports.detail.delete-title', 'Delete this issue?')}
            </DialogTitle>
            <DialogDescription>
              {t(
                'reports.delete.description',
                'Their events are removed from the server. This cannot be undone.',
              )}
            </DialogDescription>
          </DialogHeader>
          <DialogFooter>
            <Button
              variant="outline"
              size="touch"
              className="md:h-9 md:text-sm"
              disabled={busy}
              onClick={() => setConfirm(false)}
            >
              {t('reports.cancel', 'Cancel')}
            </Button>
            <Button
              variant="destructive"
              size="touch"
              className="md:h-9 md:text-sm"
              disabled={busy}
              onClick={remove}
            >
              {t('common.delete', 'Delete')}
            </Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </div>
  );
};

export default Detail;
