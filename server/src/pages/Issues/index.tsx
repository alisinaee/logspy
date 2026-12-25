import { useEventListener, useRequest } from 'ahooks';
import { useEffect, useRef, useState } from 'react';
import { Link, useNavigate, useSearchParams } from 'react-router-dom';
import { useTranslation } from 'react-i18next';
import { ArrowDown, ListFilter } from 'lucide-react';
import { PageHeader } from '@/components/PageHeader';
import { Sparkline } from '@/components/charts/Sparkline';
import { SearchField, useIsDesktop } from '@/components/panel';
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
  Sheet,
  SheetContent,
  SheetFooter,
  SheetHeader,
  SheetTitle,
} from '@/components/ui/sheet';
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
import {
  deleteIssues,
  getIssues,
  getReportSummary,
  Issue,
  IssueKind,
  IssueQuery,
  IssueSort,
  IssueStatus,
  ReportRange,
  setIssueStatus,
} from '@/apis/reports';
import { message } from '@/utils/message';
import {
  CLEARED,
  hasNarrowing,
  keepOrder,
  PAGE_SIZE,
  readFilters,
  STATUSES,
  writeFilters,
} from './issues-model';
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
} from './shared';

/** Rows stay where they are while somebody is reading or selecting them. */
const useSteadyRows = (
  incoming: Issue[] | undefined,
  queryKey: string,
  holding: () => boolean,
) => {
  const [view, setView] = useState({
    key: '',
    items: [] as Issue[],
    waiting: 0,
  });
  const released = useRef(false);
  useEffect(() => {
    if (!incoming) return;
    const hold = !released.current && holding();
    released.current = false;
    setView((prev) =>
      prev.key === queryKey && hold
        ? { key: queryKey, ...keepOrder(prev.items, incoming) }
        : { key: queryKey, items: incoming, waiting: 0 },
    );
    // Only a new answer moves rows; `holding` is read at that moment.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [incoming]);
  return {
    items: view.items,
    waiting: view.waiting,
    /** The next answer replaces the rows, as after the reader's own action. */
    release: () => {
      released.current = true;
    },
    showAll: () =>
      incoming && setView({ key: queryKey, items: incoming, waiting: 0 }),
  };
};

const Check = ({
  checked,
  label,
  onChange,
  indeterminate,
}: {
  checked: boolean;
  label: string;
  onChange: () => void;
  indeterminate?: boolean;
}) => (
  <label className="flex size-11 shrink-0 cursor-pointer items-center justify-center md:size-8">
    <input
      type="checkbox"
      className="size-4 accent-primary"
      aria-label={label}
      checked={checked}
      ref={(el) => {
        if (el) el.indeterminate = !!indeterminate;
      }}
      onChange={onChange}
    />
  </label>
);

interface RowsProps {
  items: Issue[];
  selected: Set<string>;
  toggle: (id: string) => void;
  linkTo: (issue: Issue) => string;
  onActive: (index: number) => void;
}

const TitleCell = ({
  issue,
  to,
  index,
  onActive,
}: {
  issue: Issue;
  to: string;
  index: number;
  onActive: (index: number) => void;
}) => (
  <div className="min-w-0">
    <Link
      to={to}
      data-row={index}
      onFocus={() => onActive(index)}
      dir="auto"
      className="line-clamp-2 rounded-sm text-sm font-medium [overflow-wrap:anywhere] outline-none hover:underline focus-visible:ring-2 focus-visible:ring-ring"
    >
      {issue.title}
    </Link>
    <div
      dir="auto"
      className="truncate font-mono text-xs text-muted-foreground"
    >
      {issue.culprit}
    </div>
    <div className="mt-1 flex flex-wrap items-center gap-1.5 text-xs text-muted-foreground">
      <span dir="auto" className="max-w-40 truncate">
        {issue.project}
      </span>
      <IssueLabels issue={issue} />
    </div>
  </div>
);

const IssueTable = ({
  items,
  selected,
  toggle,
  linkTo,
  onActive,
  sort,
  onSort,
  allSelected,
  toggleAll,
}: RowsProps & {
  sort: IssueSort;
  onSort: (sort: IssueSort) => void;
  allSelected: boolean;
  toggleAll: () => void;
}) => {
  const { t } = useTranslation();
  const head = (key: IssueSort, label: string, className = '') => (
    <TableHead
      aria-sort={sort === key ? 'descending' : undefined}
      className={className}
    >
      <button
        type="button"
        className="inline-flex min-h-8 items-center gap-1 rounded-sm outline-none focus-visible:ring-2 focus-visible:ring-ring"
        onClick={() => onSort(key)}
      >
        {label}
        {sort === key && <ArrowDown aria-hidden="true" className="size-3" />}
      </button>
    </TableHead>
  );
  return (
    <Table className="table-fixed tabular-nums">
      <TableHeader>
        <TableRow>
          <TableHead className="w-10">
            <Check
              label={String(
                t('reports.list.select-all', 'Select all on this page'),
              )}
              checked={allSelected}
              indeterminate={!allSelected && selected.size > 0}
              onChange={toggleAll}
            />
          </TableHead>
          <TableHead>{t('reports.list.issue', 'Issue')}</TableHead>
          <TableHead className="hidden w-28 xl:table-cell">
            {t('reports.list.trend', 'Trend')}
          </TableHead>
          {head(
            'count',
            String(t('reports.figure.events', 'Events')),
            'w-20 text-right',
          )}
          {head(
            'devices',
            String(t('reports.devices', 'Devices')),
            'w-20 text-right',
          )}
          {head('last', String(t('reports.last-seen', 'Last seen')), 'w-32')}
          <TableHead className="hidden w-24 lg:table-cell">
            {t('reports.version', 'Version')}
          </TableHead>
        </TableRow>
      </TableHeader>
      <TableBody>
        {items.map((issue, index) => (
          <TableRow
            key={issue.id}
            data-state={selected.has(issue.id) ? 'selected' : undefined}
            className="border-border/40"
          >
            <TableCell>
              <Check
                label={String(
                  t('reports.list.select', 'Select {{title}}', {
                    title: issue.title,
                  }),
                )}
                checked={selected.has(issue.id)}
                onChange={() => toggle(issue.id)}
              />
            </TableCell>
            <TableCell className="whitespace-normal">
              <TitleCell
                issue={issue}
                to={linkTo(issue)}
                index={index}
                onActive={onActive}
              />
            </TableCell>
            <TableCell className="hidden xl:table-cell">
              <Sparkline values={issue.spark} />
            </TableCell>
            <TableCell className="text-right">{issue.count}</TableCell>
            <TableCell className="text-right">{issue.devices}</TableCell>
            <TableCell>
              <When time={issue.lastSeen} />
            </TableCell>
            <TableCell className="hidden truncate lg:table-cell">
              {issue.lastVersion || '–'}
            </TableCell>
          </TableRow>
        ))}
      </TableBody>
    </Table>
  );
};

const IssueCards = ({
  items,
  selected,
  toggle,
  linkTo,
  onActive,
}: RowsProps) => {
  const { t } = useTranslation();
  return (
    <ul className="divide-y divide-border/40">
      {items.map((issue, index) => (
        <li key={issue.id} className="flex gap-1 py-2 pr-3 pl-1">
          <Check
            label={String(
              t('reports.list.select', 'Select {{title}}', {
                title: issue.title,
              }),
            )}
            checked={selected.has(issue.id)}
            onChange={() => toggle(issue.id)}
          />
          <div className="min-w-0 flex-1 pt-2">
            <TitleCell
              issue={issue}
              to={linkTo(issue)}
              index={index}
              onActive={onActive}
            />
            <div className="mt-1 text-xs text-muted-foreground tabular-nums">
              {t(
                'reports.list.summary',
                '{{events}} events · {{devices}} devices',
                {
                  events: issue.count,
                  devices: issue.devices,
                },
              )}
              {' · '}
              <When time={issue.lastSeen} />
              {issue.lastVersion && ` · ${issue.lastVersion}`}
            </div>
          </div>
        </li>
      ))}
    </ul>
  );
};

const isTyping = (target: EventTarget | null) =>
  target instanceof Element &&
  !!target.closest(
    'input, textarea, select, [contenteditable], [role="combobox"], [role="listbox"], [role="menu"], [role="dialog"], [role="tablist"]',
  );

const Issues = () => {
  const { t } = useTranslation();
  const navigate = useNavigate();
  const isDesktop = useIsDesktop();
  const [params, setParams] = useSearchParams();
  const filters = readFilters(params);
  const range = filters.range as ReportRange;
  const status = filters.status as IssueStatus;
  const query: IssueQuery = {
    project: filters.project,
    status,
    kind: filters.kind as IssueKind,
    q: filters.q.trim(),
    version: filters.version,
    os: filters.os,
    range,
    sort: filters.sort as IssueSort,
    offset: filters.offset,
    limit: PAGE_SIZE,
  };
  const queryKey = JSON.stringify(query);

  const list = useRequest(
    async () => ({ key: queryKey, ...(await getIssues(query)) }),
    { ...POLL, debounceWait: 150, refreshDeps: [queryKey] },
  );
  const { data: facets } = useRequest(
    () => getReportSummary({ project: filters.project, range }),
    { refreshDeps: [filters.project, range] },
  );
  const data = list.data?.key === queryKey ? list.data : undefined;

  const [selected, setSelected] = useState<Set<string>>(new Set());
  const [busy, setBusy] = useState(false);
  const [confirmDelete, setConfirmDelete] = useState(false);
  const [announcement, setAnnouncement] = useState('');
  const [sheetOpen, setSheetOpen] = useState(false);
  const scroller = useRef<HTMLDivElement>(null);
  const active = useRef(-1);

  const { items, waiting, showAll, release } = useSteadyRows(
    data?.items,
    queryKey,
    () =>
      selected.size > 0 ||
      (scroller.current?.scrollTop || 0) > 0 ||
      !!scroller.current?.contains(document.activeElement),
  );

  const refocus = useRef<number | null>(null);
  useEffect(() => {
    if (refocus.current === null) return;
    focusRow(refocus.current);
    refocus.current = null;
    // Only after the rows themselves changed.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [items]);

  useEffect(() => {
    setSelected(new Set());
    active.current = -1;
    if (scroller.current) scroller.current.scrollTop = 0;
  }, [queryKey]);

  const picked = items.filter((i) => selected.has(i.id)).map((i) => i.id);

  const set = (patch: Record<string, string | number>) =>
    setParams(writeFilters(params, patch), { replace: true });
  const search = params.toString() ? `?${params.toString()}` : '';
  const linkTo = (issue: Issue) => `/issues/${issue.id}${search}`;

  const toggle = (id: string) =>
    setSelected((prev) => {
      const next = new Set(prev);
      if (!next.delete(id)) next.add(id);
      return next;
    });

  const run = async (ids: string[], action: IssueStatus | 'delete') => {
    if (!ids.length || busy) return;
    setBusy(true);
    try {
      let done: string;
      if (action === 'delete') {
        const { deleted } = await deleteIssues(ids);
        done = String(
          t('reports.bulk.deleted', 'Deleted: {{n}}', { n: deleted }),
        );
      } else {
        const { changed } = await setIssueStatus(ids, action);
        const texts = {
          resolved: t('reports.bulk.resolved', 'Resolved: {{n}}', {
            n: changed,
          }),
          ignored: t('reports.bulk.ignored', 'Ignored: {{n}}', { n: changed }),
          open: t('reports.bulk.reopened', 'Reopened: {{n}}', { n: changed }),
        };
        done = String(texts[action]);
      }
      setSelected(new Set());
      setAnnouncement(done);
      message.success(done);
      // Keyboard users stay on the same line once the rows have changed.
      if (scroller.current?.contains(document.activeElement)) {
        refocus.current = active.current;
      }
      release();
      const fresh = await list.refreshAsync();
      // The acted-on rows leave at once, wherever the reader is.
      if (fresh.items.length === 0 && filters.offset) set({ offset: 0 });
    } catch (e: any) {
      const failed =
        e?.message || String(t('reports.bulk.failed', 'That did not work'));
      setAnnouncement(failed);
      message.error(failed);
    } finally {
      setBusy(false);
      setConfirmDelete(false);
    }
  };

  const focusRow = (index: number) => {
    const next = Math.max(0, Math.min(items.length - 1, index));
    scroller.current
      ?.querySelector<HTMLElement>(`[data-row="${next}"]`)
      ?.focus();
  };

  useEventListener('keydown', (event: KeyboardEvent) => {
    if (event.metaKey || event.ctrlKey || event.altKey) return;
    if (confirmDelete || isTyping(event.target) || !items.length) return;
    const key = event.key;
    if (key === 'j' || key === 'ArrowDown') {
      event.preventDefault();
      focusRow(active.current + 1);
    } else if (key === 'k' || key === 'ArrowUp') {
      event.preventDefault();
      focusRow(active.current - 1);
    } else if (key === 'Enter' && event.target === document.body) {
      const issue = items[active.current];
      if (issue) navigate(linkTo(issue));
    } else if (key === 'e' && !event.repeat) {
      const issue = items[active.current];
      if (issue && issue.status !== 'resolved') run([issue.id], 'resolved');
    }
  });

  const statusLabels: Record<IssueStatus, string> = {
    open: String(t('reports.status.open', 'Open')),
    resolved: String(t('reports.status.resolved', 'Resolved')),
    ignored: String(t('reports.status.ignored', 'Ignored')),
  };
  const counts = list.data?.counts;
  const narrowed = hasNarrowing(filters);
  const rows: RowsProps = {
    items,
    selected,
    toggle,
    linkTo,
    onActive: (index) => {
      active.current = index;
    },
  };

  const body = () => {
    if (!data && list.error) {
      return (
        <State
          error
          title={String(t('reports.list.failed', 'Could not load issues'))}
          description={list.error.message}
        >
          <RetryButton onClick={list.refresh} />
        </State>
      );
    }
    if (!data || (data.items.length > 0 && items.length === 0)) {
      return (
        <div aria-busy="true" className="flex flex-col gap-2 p-4">
          {Array.from({ length: 6 }, (_, i) => (
            <Skeleton key={i} className="h-16" />
          ))}
        </div>
      );
    }
    if (!items.length && !waiting) {
      const off = facets && !facets.enabled.errors && !facets.enabled.requests;
      if (narrowed) {
        return (
          <State
            title={String(t('reports.list.no-match', 'No matching issues'))}
          >
            <Button
              variant="outline"
              size="touch"
              className="md:h-9 md:text-sm"
              onClick={() => set(CLEARED)}
            >
              {t('reports.list.clear', 'Clear filters')}
            </Button>
          </State>
        );
      }
      return (
        <State
          title={
            status === 'open'
              ? String(t('reports.list.none-open', 'No open issues'))
              : String(t('reports.list.none', 'Nothing here'))
          }
          description={
            off ? (
              <Link to="/overview">
                {t(
                  'reports.list.off',
                  'Reports are off. Turn them on in Overview.',
                )}
              </Link>
            ) : (
              t(
                'reports.list.none-hint',
                'Nothing with this status in the chosen range.',
              )
            )
          }
        />
      );
    }
    const allSelected =
      items.length > 0 && items.every((i) => selected.has(i.id));
    return (
      <>
        {isDesktop ? (
          <IssueTable
            {...rows}
            sort={filters.sort as IssueSort}
            onSort={(sort) => set({ sort })}
            allSelected={allSelected}
            toggleAll={() =>
              setSelected(
                allSelected ? new Set() : new Set(items.map((i) => i.id)),
              )
            }
          />
        ) : (
          <IssueCards {...rows} />
        )}
        {(data.total > PAGE_SIZE || filters.offset > 0) && (
          <div className="flex flex-wrap items-center justify-center gap-3 p-3 text-sm text-muted-foreground">
            <Button
              variant="outline"
              size="touch"
              className="md:h-8 md:text-sm"
              disabled={!filters.offset}
              onClick={() =>
                set({ offset: Math.max(0, filters.offset - PAGE_SIZE) })
              }
            >
              {t('common.prev', 'Previous')}
            </Button>
            <span className="tabular-nums">
              {filters.offset + 1}–{filters.offset + data.items.length} /{' '}
              {data.total}
            </span>
            <Button
              variant="outline"
              size="touch"
              className="md:h-8 md:text-sm"
              disabled={filters.offset + PAGE_SIZE >= data.total}
              onClick={() => set({ offset: filters.offset + PAGE_SIZE })}
            >
              {t('common.next', 'Next')}
            </Button>
          </div>
        )}
      </>
    );
  };

  const bulk = (action: IssueStatus, label: string) =>
    status !== action && (
      <Button
        variant="outline"
        className="h-11 md:h-8"
        disabled={busy}
        onClick={() => run(picked, action)}
      >
        {label}
      </Button>
    );

  const filterCount =
    [filters.project, filters.kind, filters.version, filters.os].filter(Boolean)
      .length + (filters.sort === 'last' ? 0 : 1);

  const selects = (wide = '') => (
    <>
      <FilterSelect
        className={wide}
        label={String(t('reports.filter.project', 'Project'))}
        value={filters.project}
        options={namedOptions(
          String(t('reports.filter.all-projects', 'All projects')),
          facets?.projects || [],
          filters.project,
        )}
        onChange={(project) => set({ project })}
      />
      <FilterSelect
        className={wide}
        label={String(t('reports.filter.kind', 'Kind'))}
        value={filters.kind}
        options={[
          {
            value: 'all',
            label: String(t('reports.filter.all-kinds', 'All kinds')),
          },
          {
            value: 'error',
            label: String(t('reports.chart.errors', 'Errors')),
          },
          {
            value: 'request',
            label: String(t('reports.chart.requests', 'Failed requests')),
          },
        ]}
        onChange={(kind) => set({ kind })}
      />
      <FilterSelect
        className={wide}
        label={String(t('reports.version', 'Version'))}
        value={filters.version}
        options={namedOptions(
          String(t('reports.filter.all-versions', 'All versions')),
          facets?.versions.map((v) => v.name) || [],
          filters.version,
        )}
        onChange={(version) => set({ version })}
      />
      <FilterSelect
        className={wide}
        label={String(t('reports.filter.system', 'System'))}
        value={filters.os}
        options={namedOptions(
          String(t('reports.filter.all-systems', 'All systems')),
          facets?.systems.map((v) => v.name) || [],
          filters.os,
        )}
        onChange={(os) => set({ os })}
      />
      <FilterSelect
        className={wide}
        label={String(t('reports.filter.sort', 'Sort'))}
        value={filters.sort}
        options={[
          {
            value: 'last',
            label: String(t('reports.last-seen', 'Last seen')),
          },
          {
            value: 'first',
            label: String(t('reports.first-seen', 'First seen')),
          },
          {
            value: 'count',
            label: String(t('reports.filter.most-events', 'Most events')),
          },
          {
            value: 'devices',
            label: String(t('reports.filter.most-devices', 'Most devices')),
          },
        ]}
        onChange={(sort) => set({ sort: sort || 'last' })}
      />
    </>
  );

  return (
    <div className="flex h-full min-h-0 flex-1 flex-col">
      <PageHeader
        title={t('nav.issues', 'Issues')}
        actions={
          <RangeSwitch value={range} onChange={(v) => set({ range: v })} />
        }
      >
        <div
          role="group"
          aria-label={String(t('reports.list.status', 'Status'))}
          className="mb-2 flex gap-1 overflow-x-auto"
        >
          {(STATUSES as IssueStatus[]).map((s) => (
            <Button
              key={s}
              variant={status === s ? 'secondary' : 'ghost'}
              className={`h-11 md:h-8 ${
                status === s ? '' : 'text-muted-foreground'
              }`}
              aria-pressed={status === s}
              onClick={() => set({ status: s })}
            >
              {statusLabels[s]}
              <span className="text-xs tabular-nums">{counts?.[s]}</span>
            </Button>
          ))}
        </div>
        <div className="flex flex-wrap items-center gap-2">
          <SearchField
            className="min-w-40 basis-40 md:min-w-48 md:basis-48"
            value={filters.q}
            onChange={(q) => set({ q })}
            label={String(t('reports.filter.search', 'Search issues'))}
          />
          {isDesktop ? (
            selects()
          ) : (
            <Button
              variant="outline"
              className="h-11"
              onClick={() => setSheetOpen(true)}
            >
              <ListFilter />
              {t('common.filter', 'Filter')}
              {filterCount > 0 && (
                <Badge>
                  {filterCount}
                  <span className="sr-only">
                    {t('connections.active-filters', 'active filters')}
                  </span>
                </Badge>
              )}
            </Button>
          )}
        </div>
      </PageHeader>

      {picked.length > 0 && (
        <div
          role="toolbar"
          aria-label={String(t('reports.bulk.label', 'Selected issues'))}
          className="flex shrink-0 flex-wrap items-center gap-2 border-b border-border/40 bg-card px-4 py-2"
        >
          <span className="mr-auto text-sm tabular-nums">
            {t('reports.bulk.selected', '{{n}} selected', { n: picked.length })}
          </span>
          {bulk('resolved', String(t('reports.action.resolve', 'Resolve')))}
          {bulk('ignored', String(t('reports.action.ignore', 'Ignore')))}
          {bulk('open', String(t('reports.action.reopen', 'Reopen')))}
          <Button
            variant="destructive"
            className="h-11 md:h-8"
            disabled={busy}
            onClick={() => setConfirmDelete(true)}
          >
            {t('common.delete', 'Delete')}
          </Button>
        </div>
      )}
      <div role="status" className="sr-only">
        {announcement}
      </div>

      <div ref={scroller} className="relative min-h-0 flex-1 overflow-y-auto">
        {data && list.error && (
          <div className="px-4 py-2">
            <Stale onRetry={list.refresh} />
          </div>
        )}
        {waiting > 0 && (
          <div className="sticky top-0 z-10 flex justify-center bg-background py-1">
            <Button
              variant="secondary"
              className="h-11 md:h-8"
              onClick={() => {
                showAll();
                if (scroller.current) scroller.current.scrollTop = 0;
              }}
            >
              {t('reports.list.waiting', 'Show new issues ({{n}})', {
                n: waiting,
              })}
            </Button>
          </div>
        )}
        {body()}
      </div>

      <Sheet open={sheetOpen && !isDesktop} onOpenChange={setSheetOpen}>
        <SheetContent
          side="bottom"
          className="max-h-[85dvh] pb-[env(safe-area-inset-bottom)]"
        >
          <SheetHeader className="pb-0">
            <SheetTitle>{t('common.filter', 'Filter')}</SheetTitle>
          </SheetHeader>
          <div className="flex flex-col gap-2 overflow-y-auto px-4">
            {selects('w-full max-w-none')}
          </div>
          <SheetFooter className="flex-row">
            <Button
              variant="outline"
              size="touch"
              className="flex-1"
              disabled={!filterCount}
              onClick={() =>
                set({
                  project: '',
                  kind: '',
                  version: '',
                  os: '',
                  sort: 'last',
                })
              }
            >
              {t('common.clear', 'Clear')}
            </Button>
            <Button
              size="touch"
              className="flex-1"
              onClick={() => setSheetOpen(false)}
            >
              {t('common.close', 'Close')}
            </Button>
          </SheetFooter>
        </SheetContent>
      </Sheet>

      <Dialog
        open={confirmDelete}
        onOpenChange={(open) => !busy && setConfirmDelete(open)}
      >
        <DialogContent>
          <DialogHeader>
            <DialogTitle>
              {t('reports.delete.title', 'Delete {{n}} issues?', {
                n: picked.length,
              })}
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
              onClick={() => setConfirmDelete(false)}
            >
              {t('reports.cancel', 'Cancel')}
            </Button>
            <Button
              variant="destructive"
              size="touch"
              className="md:h-9 md:text-sm"
              disabled={busy}
              onClick={() => run(picked, 'delete')}
            >
              {t('common.delete', 'Delete')}
            </Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </div>
  );
};

export default Issues;
