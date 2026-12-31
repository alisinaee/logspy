import { getSpyRoom } from '@/apis';
import {
  AllBrowserTypes,
  ClientRoomInfo,
  OS_CONFIG,
  getBrowserName,
  parseUserAgent,
} from '@/utils/brand';
import { useRequest } from 'ahooks';
import { useEffect, useMemo, useRef, useState } from 'react';
import { useTranslation } from 'react-i18next';
import {
  AlertTriangle,
  CircleAlert,
  Inbox,
  LayoutGrid,
  List,
  ListFilter,
  Search,
  X,
} from 'lucide-react';
import {
  Table,
  TableBody,
  TableCell,
  TableHead,
  TableHeader,
  TableRow,
} from '@/components/ui/table';
import { DebugButton } from './DebugButton';
import { RoomCard } from './RoomCard';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Badge } from '@/components/ui/badge';
import { Alert, AlertDescription } from '@/components/ui/alert';
import { Card } from '@/components/ui/card';
import { PageHeader } from '@/components/PageHeader';
import { Skeleton } from '@/components/ui/skeleton';
import {
  Empty,
  EmptyContent,
  EmptyDescription,
  EmptyHeader,
  EmptyMedia,
  EmptyTitle,
} from '@/components/ui/empty';
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from '@/components/ui/select';
import {
  Sheet,
  SheetContent,
  SheetDescription,
  SheetFooter,
  SheetHeader,
  SheetTitle,
} from '@/components/ui/sheet';
import { message } from '@/utils/message';
import { parseDeviceTags } from '@/utils/device-tags';
import { SecretModal } from './DebugButton/SecretModal';
import { matchesState, StateFilter, TrackingBar } from './TrackingBar';
import { useRoomSecrets } from './useRoomSecrets';

const MAXIMUM_CONNECTIONS = 30;

const sortConnections = (data: ClientRoomInfo[]) => {
  const [valid, invalid] = (data || []).reduce(
    (acc, cur) => {
      const hasClient =
        cur.connections.findIndex((i) => i.userId === 'Client') > -1;
      if (hasClient) acc[0].push(cur);
      else acc[1].push(cur);
      return acc;
    },
    [[], []] as I.SpyRoom[][],
  );

  // Sort active rooms by creation time (oldest first).
  const ascWithCreatedAtForInvalid = valid.sort((a, b) => {
    if (a.createdAt < b.createdAt) {
      return -1;
    }
    return 1;
  });
  // Sort inactive rooms by last activity time (newest first).
  const ascWithActiveAtForInvalid = invalid.sort((a, b) => {
    if (a.activeAt > b.activeAt) {
      return -1;
    }
    return 1;
  });

  return [...ascWithCreatedAtForInvalid, ...ascWithActiveAtForInvalid];
};

const ALL = 'all';

interface Filters {
  os: string;
  browser: string;
}
const EMPTY_FILTERS: Filters = { os: '', browser: '' };

const filterConnections = (
  data: ClientRoomInfo[],
  query: string,
  { os, browser }: Filters,
) => {
  const q = query.trim().toLowerCase();
  return data.filter((i) => {
    if (q) {
      const device = parseDeviceTags(i.tags);
      const hit = [
        i.address,
        decodeURI(i.group || ''),
        i.tags.title,
        device?.userId,
        ...Object.entries(device?.traits || {}).map(([k, v]) => `${k}: ${v}`),
      ].some((v) =>
        String(v ?? '')
          .toLowerCase()
          .includes(q),
      );
      if (!hit) return false;
    }
    return (
      (!os || i.os.type === os) &&
      (!browser || i.browser.type.toLowerCase().includes(browser))
    );
  });
};

const useIsDesktop = () => {
  const [matches, setMatches] = useState(
    () => window.matchMedia('(min-width: 768px)').matches,
  );
  useEffect(() => {
    const mql = window.matchMedia('(min-width: 768px)');
    const onChange = () => setMatches(mql.matches);
    mql.addEventListener('change', onChange);
    return () => mql.removeEventListener('change', onChange);
  }, []);
  return matches;
};

const RoomList = () => {
  const { t } = useTranslation();
  const isDesktop = useIsDesktop();

  const [query, setQuery] = useState('');
  const [filters, setFilters] = useState<Filters>(EMPTY_FILTERS);
  const [draft, setDraft] = useState<Filters>(EMPTY_FILTERS);
  const [sheetOpen, setSheetOpen] = useState(false);
  const [stateFilter, setStateFilter] = useState<StateFilter>('all');
  const [viewMode, setViewMode] = useState<'grid' | 'list'>(() => {
    try {
      return window.localStorage.getItem('logspy.devicesView') === 'list'
        ? 'list'
        : 'grid';
    } catch {
      return 'grid';
    }
  });
  const setView = (mode: 'grid' | 'list') => {
    setViewMode(mode);
    try {
      window.localStorage.setItem('logspy.devicesView', mode);
    } catch {
      // Ignore storage errors.
    }
  };

  const showLoadingRef = useRef(false);
  const {
    loading,
    data: connectionList = [],
    error,
    runAsync: requestConnections,
  } = useRequest(
    async (group = '') => {
      const res = await getSpyRoom(group);
      return res.data?.map((conn) => {
        const { os, browser } = parseUserAgent(conn.name);
        return {
          ...conn,
          os,
          browser,
        };
      });
    },
    {
      pollingInterval: 5000,
      pollingWhenHidden: false,
      pollingErrorRetryCount: 0,
      onError(e) {
        message.error(e.message);
      },
      onFinally() {
        showLoadingRef.current = true;
      },
    },
  );

  const { modalRef, getSecret, forgetSecret } = useRoomSecrets();
  const handlers = useMemo(
    () => ({
      getSecret,
      forgetSecret,
      refresh: () => requestConnections('').catch(() => undefined),
    }),
    [getSecret, forgetSecret, requestConnections],
  );
  const hasDeviceControls = useMemo(
    () => connectionList.some((room) => parseDeviceTags(room.tags)),
    [connectionList],
  );
  // Without such devices the filter is hidden, so it must not apply.
  const activeState = hasDeviceControls ? stateFilter : 'all';

  const browserOptions = useMemo(() => {
    return AllBrowserTypes.filter((browser) => {
      return connectionList?.some(
        (conn) => conn.browser.type.toLocaleLowerCase() === browser,
      );
    }).map((name) => ({ value: name as string, label: getBrowserName(name) }));
  }, [connectionList]);

  const osItems = useMemo(
    () => [
      { value: ALL, label: t('connections.select-os') as string },
      ...Object.entries(OS_CONFIG).map(([value, conf]) => ({
        value,
        label: conf.label,
      })),
    ],
    [t],
  );
  const browserItems = useMemo(
    () => [
      { value: ALL, label: t('connections.select-browser') as string },
      ...browserOptions,
    ],
    [browserOptions, t],
  );

  const activeFilterCount = (filters.os ? 1 : 0) + (filters.browser ? 1 : 0);
  const hasActiveFilters =
    activeFilterCount > 0 || !!query.trim() || activeState !== 'all';

  const matched = useMemo(
    () =>
      filterConnections(connectionList, query, filters).filter((room) =>
        matchesState(room, activeState),
      ),
    [connectionList, query, filters, activeState],
  );
  const showMaximumAlert = matched.length > MAXIMUM_CONNECTIONS;
  const list = useMemo(
    () => sortConnections(matched.slice(0, MAXIMUM_CONNECTIONS)),
    [matched],
  );

  const retry = () => {
    requestConnections('').catch((e: any) => message.error(e.message));
  };
  const clearAll = () => {
    setQuery('');
    setFilters(EMPTY_FILTERS);
    setDraft(EMPTY_FILTERS);
    setStateFilter('all');
  };
  const openSheet = (open: boolean) => {
    if (open) setDraft(filters);
    setSheetOpen(open);
  };

  const osLabel = filters.os
    ? OS_CONFIG[filters.os as keyof typeof OS_CONFIG]?.label || filters.os
    : '';
  const browserLabel = filters.browser ? getBrowserName(filters.browser) : '';

  const renderBody = () => {
    if (loading && !showLoadingRef.current) {
      return (
        <div className="grid gap-3 p-3 sm:grid-cols-2 xl:grid-cols-3 2xl:grid-cols-4">
          {Array.from({ length: 6 }).map((_, i) => (
            <Card key={i} className="gap-3 p-4" aria-hidden="true">
              <Skeleton className="h-5 w-16" />
              <Skeleton className="h-4 w-3/4" />
              <Skeleton className="h-4 w-1/2" />
              <Skeleton className="h-11 w-full md:h-9" />
            </Card>
          ))}
        </div>
      );
    }
    if (error) {
      return (
        <div className="flex min-h-full p-3">
          <Empty>
            <EmptyHeader>
              <EmptyMedia variant="icon">
                <CircleAlert className="text-destructive" />
              </EmptyMedia>
              <EmptyTitle>
                {t('connections.load-failed', {
                  defaultValue: 'Could not load devices',
                })}
              </EmptyTitle>
              <EmptyDescription>{error.message}</EmptyDescription>
            </EmptyHeader>
            <EmptyContent>
              <Button
                size="touch"
                variant="outline"
                className="md:h-9 md:text-sm"
                onClick={retry}
              >
                {t('common.retry', { defaultValue: 'Retry' })}
              </Button>
            </EmptyContent>
          </Empty>
        </div>
      );
    }
    if (list.length === 0) {
      return (
        <div className="flex min-h-full p-3">
          <Empty>
            <EmptyHeader>
              <EmptyMedia variant="icon">
                <Inbox />
              </EmptyMedia>
              <EmptyTitle>
                {hasActiveFilters
                  ? t('connections.no-match', {
                      defaultValue: 'No matching devices',
                    })
                  : t('connections.no-devices', {
                      defaultValue: 'No devices connected',
                    })}
              </EmptyTitle>
              {!hasActiveFilters && (
                <EmptyDescription>
                  {t('connections.no-devices-hint', {
                    defaultValue:
                      'Open the app with debugging enabled, then refresh',
                  })}
                </EmptyDescription>
              )}
            </EmptyHeader>
            {hasActiveFilters && (
              <EmptyContent>
                <Button
                  size="touch"
                  variant="outline"
                  className="md:h-9 md:text-sm"
                  onClick={clearAll}
                >
                  {t('connections.clear-filters', {
                    defaultValue: 'Clear filters',
                  })}
                </Button>
              </EmptyContent>
            )}
          </Empty>
        </div>
      );
    }
    if (viewMode === 'list' && isDesktop) {
      return (
        <div className="p-4">
          <div className="overflow-hidden rounded-xl border border-border/70 bg-card">
            <Table>
              <TableHeader>
                <TableRow className="border-border/60 hover:bg-transparent">
                  <TableHead>Device</TableHead>
                  <TableHead>Project</TableHead>
                  <TableHead>OS</TableHead>
                  <TableHead>Platform</TableHead>
                  <TableHead>Status</TableHead>
                  <TableHead className="w-28 text-right">Inspect</TableHead>
                </TableRow>
              </TableHeader>
              <TableBody>
                {list.map((room) => {
                  const { os, browser } = parseUserAgent(room.name);
                  const device = parseDeviceTags(room.tags);
                  const offline =
                    !!device &&
                    !room.connections.some((c) => c.userId === 'Client');
                  return (
                    <TableRow
                      key={room.address}
                      className="border-border/50 hover:bg-muted/40"
                    >
                      <TableCell>
                        <div className="flex items-center gap-2">
                          <code className="font-mono text-xs font-semibold">
                            {room.address.slice(0, 4)}
                          </code>
                          {room.tags.title && (
                            <span className="max-w-48 truncate text-xs text-muted-foreground">
                              {String(room.tags.title)}
                            </span>
                          )}
                        </div>
                      </TableCell>
                      <TableCell className="text-xs text-muted-foreground">
                        {decodeURI(room.group || '')}
                      </TableCell>
                      <TableCell className="text-xs">
                        <span className="inline-flex items-center gap-1.5">
                          <img src={os.logo} alt="" className="size-3.5" />
                          {`${os.name} ${os.version}`.trim()}
                        </span>
                      </TableCell>
                      <TableCell className="text-xs text-muted-foreground">
                        {`${browser.name} ${browser.version}`.trim()}
                      </TableCell>
                      <TableCell>
                        <span className="inline-flex items-center gap-1.5 text-xs">
                          <span
                            className={`size-2 rounded-full ${
                              offline ? 'border border-muted-foreground' : 'bg-success'
                            }`}
                          />
                          {offline ? 'Offline' : 'Live'}
                        </span>
                      </TableCell>
                      <TableCell className="text-right">
                        <DebugButton room={room} />
                      </TableCell>
                    </TableRow>
                  );
                })}
              </TableBody>
            </Table>
          </div>
        </div>
      );
    }
    return (
      <div className="grid gap-3 p-4 sm:grid-cols-2 xl:grid-cols-3 2xl:grid-cols-4">
        {list.map((room) => (
          <RoomCard key={room.address} room={room} handlers={handlers} />
        ))}
      </div>
    );
  };

  const chip = (label: string, onRemove: () => void) => (
    <Button
      key={label}
      type="button"
      variant="secondary"
      size="touch"
      className="min-w-0 gap-1 px-3 text-xs md:h-6 md:min-h-6 md:px-2"
      aria-label={
        t('connections.remove-filter', {
          defaultValue: 'Remove filter {{name}}',
          name: label,
        }) as string
      }
      onClick={onRemove}
    >
      {label}
      <X className="size-3" />
    </Button>
  );

  return (
    <div className="flex h-full min-h-0 flex-1 flex-col bg-background text-foreground">
      <PageHeader
        title={t('nav.devices', { defaultValue: 'Devices' })}
        className="[&>div>div:last-child]:w-full sm:[&>div>div:last-child]:w-auto"
        actions={
          <>
            <div className="relative min-w-0 flex-1 sm:w-72 sm:flex-none">
              <Search
                aria-hidden="true"
                className="pointer-events-none absolute top-1/2 left-3 size-4 -translate-y-1/2 text-muted-foreground"
              />
              <Input
                type="search"
                aria-label={
                  t('connections.search-label', {
                    defaultValue: 'Search devices',
                  }) as string
                }
                placeholder={
                  t('connections.search-placeholder', {
                    defaultValue: 'Search device ID, project or title',
                  }) as string
                }
                value={query}
                onChange={(e) => setQuery(e.target.value)}
                className="h-11 pl-9 text-base md:h-9 md:text-sm"
              />
            </div>
            {isDesktop && (
              <div className="inline-flex rounded-lg bg-muted p-0.5">
                <Button
                  type="button"
                  variant="ghost"
                  size="icon-sm"
                  aria-label="Grid view"
                  aria-pressed={viewMode === 'grid'}
                  className={
                    viewMode === 'grid'
                      ? 'bg-background text-foreground shadow-sm'
                      : 'text-muted-foreground'
                  }
                  onClick={() => setView('grid')}
                >
                  <LayoutGrid className="size-3.5" />
                </Button>
                <Button
                  type="button"
                  variant="ghost"
                  size="icon-sm"
                  aria-label="List view"
                  aria-pressed={viewMode === 'list'}
                  className={
                    viewMode === 'list'
                      ? 'bg-background text-foreground shadow-sm'
                      : 'text-muted-foreground'
                  }
                  onClick={() => setView('list')}
                >
                  <List className="size-3.5" />
                </Button>
              </div>
            )}
            <Button
              variant="outline"
              size="touch"
              className="md:h-9 md:min-h-0 md:text-sm"
              onClick={() => openSheet(true)}
            >
              <ListFilter />
              {t('common.filter')}
              {activeFilterCount > 0 && (
                <Badge>
                  {activeFilterCount}
                  <span className="sr-only">
                    {t('connections.active-filters', {
                      defaultValue: 'active filters',
                    })}
                  </span>
                </Badge>
              )}
            </Button>
          </>
        }
      />

      <div className="flex shrink-0 flex-wrap items-center gap-2 px-3 pt-3">
        <span className="text-xs text-muted-foreground" aria-live="polite">
          {t('connections.device-count', {
            defaultValue: '{{count}} devices',
            count: matched.length,
          })}
        </span>
        {filters.os &&
          chip(osLabel, () => setFilters((f) => ({ ...f, os: '' })))}
        {filters.browser &&
          chip(browserLabel, () => setFilters((f) => ({ ...f, browser: '' })))}
      </div>

      {hasDeviceControls && (
        <TrackingBar
          rooms={list}
          filter={stateFilter}
          onFilter={setStateFilter}
          handlers={handlers}
        />
      )}

      <div className="relative min-h-0 flex-1 overflow-y-auto">
        {showMaximumAlert && (
          <div className="px-3 pt-3">
            <Alert>
              <AlertTriangle className="text-warning" />
              <AlertDescription>
                {t('connections.maximum-alert')}
              </AlertDescription>
            </Alert>
          </div>
        )}
        {renderBody()}
      </div>

      <SecretModal ref={modalRef} />

      <Sheet open={sheetOpen} onOpenChange={openSheet}>
        <SheetContent
          side={isDesktop ? 'right' : 'bottom'}
          className="max-h-[85dvh] md:max-h-none"
        >
          <SheetHeader>
            <SheetTitle>{t('common.filter')}</SheetTitle>
            <SheetDescription className="sr-only">
              {t('connections.filter-desc', {
                defaultValue: 'Filter devices by OS and platform',
              })}
            </SheetDescription>
          </SheetHeader>
          <div className="flex flex-1 flex-col gap-4 overflow-y-auto px-4">
            <div className="flex flex-col gap-2">
              <label
                htmlFor="filter-os"
                className="text-xs font-medium text-muted-foreground"
              >
                {t('common.os', { defaultValue: 'OS' })}
              </label>
              <Select
                items={osItems}
                value={draft.os || ALL}
                onValueChange={(v) =>
                  setDraft((d) => ({ ...d, os: !v || v === ALL ? '' : v }))
                }
              >
                <SelectTrigger
                  id="filter-os"
                  className="h-11 w-full text-base md:h-9 md:text-sm"
                >
                  <SelectValue />
                </SelectTrigger>
                <SelectContent alignItemWithTrigger={false}>
                  {osItems.map((i) => (
                    <SelectItem key={i.value} value={i.value}>
                      {i.label}
                    </SelectItem>
                  ))}
                </SelectContent>
              </Select>
            </div>
            <div className="flex flex-col gap-2">
              <label
                htmlFor="filter-platform"
                className="text-xs font-medium text-muted-foreground"
              >
                {t('devtool.platform', { defaultValue: 'Platform' })}
              </label>
              <Select
                items={browserItems}
                value={draft.browser || ALL}
                onValueChange={(v) =>
                  setDraft((d) => ({
                    ...d,
                    browser: !v || v === ALL ? '' : v,
                  }))
                }
              >
                <SelectTrigger
                  id="filter-platform"
                  className="h-11 w-full text-base md:h-9 md:text-sm"
                >
                  <SelectValue />
                </SelectTrigger>
                <SelectContent alignItemWithTrigger={false}>
                  {browserItems.map((i) => (
                    <SelectItem key={i.value} value={i.value}>
                      {i.label}
                    </SelectItem>
                  ))}
                </SelectContent>
              </Select>
            </div>
          </div>
          <SheetFooter className="flex-row gap-2 pb-[max(1rem,env(safe-area-inset-bottom))]">
            <Button
              variant="outline"
              size="touch"
              className="flex-1 md:h-9 md:text-sm"
              onClick={() => {
                setDraft(EMPTY_FILTERS);
                setFilters(EMPTY_FILTERS);
                setSheetOpen(false);
              }}
            >
              {t('common.reset')}
            </Button>
            <Button
              size="touch"
              className="flex-1 md:h-9 md:text-sm"
              onClick={() => {
                setFilters(draft);
                setSheetOpen(false);
              }}
            >
              {t('connections.apply', { defaultValue: 'Apply' })}
            </Button>
          </SheetFooter>
        </SheetContent>
      </Sheet>
    </div>
  );
};

export default RoomList;
