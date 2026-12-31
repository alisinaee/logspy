import { useState } from 'react';
import { useTranslation } from 'react-i18next';
import copy from 'copy-to-clipboard';
import {
  ArrowLeftRight,
  ChevronRight,
  CircleAlert,
  Copy,
  LucideIcon,
  Route,
  ScrollText,
} from 'lucide-react';
import { Button } from '@/components/ui/button';
import type { ReportCrumb, ReportEvent } from '@/apis/reports';
import { message } from '@/utils/message';
import { cn } from '@/lib/utils';
import {
  appText,
  beforeText,
  deviceText,
  foldStack,
  safeHttpUrl,
  statusText,
} from './issues-model';

const CRUMB_META: Record<
  ReportCrumb['kind'],
  { icon: LucideIcon; label: string }
> = {
  log: { icon: ScrollText, label: 'LOG' },
  route: { icon: Route, label: 'ROUTE' },
  request: { icon: ArrowLeftRight, label: 'HTTP' },
  error: { icon: CircleAlert, label: 'ERROR' },
};

const Heading = ({ children }: { children: string }) => (
  <h2 className="m-0 text-[13px] font-semibold tracking-tight">{children}</h2>
);

const parseFrameDisplay = (line: string) => {
  const vm = line.trim().match(/^#\d+\s+(.+?)\s+\((.+?)\)$/);
  if (vm) return { fn: vm[1], loc: vm[2] };
  const js = line.trim().match(/^at\s+(?:(.+?)\s+\((.+)\)|(\S+))$/);
  if (js) return { fn: js[1] || '<anonymous>', loc: js[2] || js[3] || '' };
  return { fn: line.trim(), loc: '' };
};

const TagPill = ({ label, value }: { label: string; value: string }) => (
  <span className="inline-flex max-w-full items-center overflow-hidden rounded-md border border-border/70 bg-background/60 text-[11px]">
    <span className="border-r border-border/60 bg-muted/60 px-1.5 py-0.5 font-mono text-muted-foreground">
      {label}
    </span>
    <span
      dir="auto"
      className="truncate px-1.5 py-0.5 font-mono text-foreground"
      title={value}
    >
      {value}
    </span>
  </span>
);

const EventTagsBar = ({ event }: { event: ReportEvent }) => {
  const entries: Array<[string, string]> = [];
  const app = appText(event.app);
  const dev = deviceText(event.device);
  if (app) entries.push(['app', app]);
  if (dev) entries.push(['device', dev]);
  if (event.user) entries.push(['user', event.user]);
  if (event.route) entries.push(['route', event.route]);
  if (event.source) entries.push(['source', event.source]);
  Object.entries(event.tags || {}).forEach(([k, v]) => {
    if (v) entries.push([k, v]);
  });
  if (entries.length === 0) return null;
  return (
    <div className="flex flex-wrap gap-1.5">
      {entries.map(([k, v]) => (
        <TagPill key={`${k}-${v}`} label={k} value={v} />
      ))}
    </div>
  );
};

const Stack = ({ stack }: { stack: string }) => {
  const { t } = useTranslation();
  const [mode, setMode] = useState<'in-app' | 'full'>('in-app');
  const [open, setOpen] = useState<Set<number>>(new Set());
  const groups = foldStack(stack);

  return (
    <section className="overflow-hidden rounded-xl border border-border/70 bg-card">
      <div className="flex flex-wrap items-center justify-between gap-2 border-b border-border/60 px-4 py-2.5">
        <Heading>{String(t('reports.event.stack', 'Stack trace'))}</Heading>
        <div className="flex items-center gap-2">
          <div className="inline-flex rounded-md bg-muted p-0.5 text-[11px]">
            <button
              type="button"
              onClick={() => setMode('in-app')}
              className={cn(
                'rounded px-2 py-0.5 font-medium transition-colors',
                mode === 'in-app'
                  ? 'bg-background text-foreground shadow-sm'
                  : 'text-muted-foreground hover:text-foreground',
              )}
            >
              In-App
            </button>
            <button
              type="button"
              onClick={() => setMode('full')}
              className={cn(
                'rounded px-2 py-0.5 font-medium transition-colors',
                mode === 'full'
                  ? 'bg-background text-foreground shadow-sm'
                  : 'text-muted-foreground hover:text-foreground',
              )}
            >
              Full
            </button>
          </div>
          <Button
            variant="ghost"
            size="xs"
            onClick={() => {
              if (copy(stack)) {
                message.success(String(t('common.copied', 'Copied')));
              }
            }}
          >
            <Copy />
            {t('reports.event.copy-stack', 'Copy')}
          </Button>
        </div>
      </div>
      <div dir="ltr" className="divide-y divide-border/40 font-mono text-xs">
        {groups.map((group, i) => {
          const collapsed =
            mode === 'in-app' && group.framework && !open.has(i);
          if (collapsed) {
            return (
              <button
                key={i}
                type="button"
                aria-expanded={false}
                className="flex w-full items-center gap-2 bg-muted/20 px-4 py-1.5 text-left text-[11px] text-muted-foreground transition-colors hover:bg-muted/40 hover:text-foreground"
                onClick={() => setOpen(new Set(open).add(i))}
              >
                <ChevronRight className="size-3.5 shrink-0 opacity-70" />
                {group.lines.length === 1
                  ? t('reports.event.frame', '1 framework frame')
                  : t('reports.event.frames', '{{n}} framework frames', {
                      n: group.lines.length,
                    })}
              </button>
            );
          }
          return group.lines.map((line: string, j: number) => {
            const { fn, loc } = parseFrameDisplay(line);
            return (
              <div
                key={`${i}-${j}`}
                className={cn(
                  'flex flex-wrap items-baseline justify-between gap-x-4 gap-y-0.5 px-4 py-2',
                  group.framework
                    ? 'text-muted-foreground'
                    : 'border-l-2 border-primary/80 bg-primary/[0.04] text-foreground',
                )}
              >
                <span
                  className={cn(
                    'break-all',
                    !group.framework && 'font-medium text-foreground',
                  )}
                >
                  {fn}
                </span>
                {loc && (
                  <span className="break-all text-[11px] text-muted-foreground">
                    {loc}
                  </span>
                )}
              </div>
            );
          });
        })}
      </div>
    </section>
  );
};

const RequestFacts = ({
  request,
}: {
  request: NonNullable<ReportEvent['request']>;
}) => {
  const { t } = useTranslation();
  const href = safeHttpUrl(request.url);
  const status = `${statusText(request.status)} ${request.statusText || ''}`;
  const facts: Array<[string, string]> = [
    [String(t('reports.event.method', 'Method')), request.method],
    [String(t('reports.event.status', 'Status')), status.trim()],
  ];
  if (request.durationMs != null) {
    facts.push([
      String(t('network.duration', 'Duration')),
      `${request.durationMs} ms`,
    ]);
  }
  return (
    <section className="rounded-xl border border-border/70 bg-card p-4">
      <div className="mb-2.5">
        <Heading>{String(t('reports.event.request', 'Request'))}</Heading>
      </div>
      <dl className="grid grid-cols-[auto_minmax(0,1fr)] gap-x-4 gap-y-1.5 text-xs">
        {facts.map(([label, value]) => (
          <div key={label} className="contents">
            <dt className="text-muted-foreground">{label}</dt>
            <dd className="font-mono break-words text-foreground">{value}</dd>
          </div>
        ))}
        <dt className="text-muted-foreground">URL</dt>
        <dd dir="ltr" className="font-mono leading-5 break-all">
          {href ? (
            <a
              href={href}
              target="_blank"
              rel="noreferrer noopener"
              className="text-primary-text hover:underline"
            >
              {request.url}
            </a>
          ) : (
            request.url
          )}
        </dd>
      </dl>
    </section>
  );
};

const Timeline = ({ event }: { event: ReportEvent }) => {
  const { t } = useTranslation();
  const crumbs = event.crumbs || [];
  return (
    <section className="rounded-xl border border-border/70 bg-card p-4">
      <div className="mb-3">
        <Heading>
          {String(t('reports.event.before', 'Breadcrumbs'))}
        </Heading>
      </div>
      {crumbs.length === 0 ? (
        <p className="text-xs text-muted-foreground">
          {t('reports.event.no-steps', 'No steps came with this event.')}
        </p>
      ) : (
        <ol className="relative ml-2.5 flex flex-col gap-3 border-l border-border/70 pl-5">
          {crumbs.map((crumb, i) => {
            const meta = CRUMB_META[crumb.kind] || CRUMB_META.log;
            const Icon = meta.icon;
            const dotTone = {
              error: 'border-destructive/60 bg-destructive/15 text-destructive',
              warn: 'border-warning/60 bg-warning/15 text-warning',
              info: 'border-border bg-background text-muted-foreground',
            }[crumb.level];
            return (
              <li key={i} className="relative flex flex-col gap-1">
                <span
                  aria-hidden="true"
                  className={cn(
                    'absolute -left-[29px] top-0.5 flex size-4 items-center justify-center rounded-full border',
                    dotTone,
                  )}
                >
                  <Icon className="size-2.5" />
                </span>
                <div className="flex flex-wrap items-center gap-2 text-[11px]">
                  <span className="rounded bg-muted px-1.5 py-px font-mono text-[10px] font-medium text-muted-foreground">
                    {meta.label}
                  </span>
                  <span className="text-muted-foreground tabular-nums">
                    {beforeText(crumb.time, event.time)}
                  </span>
                </div>
                <span
                  dir="auto"
                  className="font-mono text-xs leading-5 break-all whitespace-pre-wrap text-foreground"
                >
                  {crumb.text}
                </span>
              </li>
            );
          })}
        </ol>
      )}
    </section>
  );
};

export const EventView = ({ event }: { event: ReportEvent }) => {
  const { t } = useTranslation();
  return (
    <div className="flex flex-col gap-4">
      <EventTagsBar event={event} />
      <section className="rounded-xl border border-border/70 bg-card p-4">
        <div className="mb-2">
          <Heading>{String(t('reports.event.message', 'Message'))}</Heading>
        </div>
        <pre
          dir="auto"
          className="max-h-60 overflow-auto rounded-lg border border-border/50 bg-background/60 p-3 font-mono text-xs leading-5 break-all whitespace-pre-wrap"
        >
          {event.message}
        </pre>
      </section>
      {event.stack && <Stack key={event.id} stack={event.stack} />}
      {event.request && <RequestFacts request={event.request} />}
      <Timeline event={event} />
    </div>
  );
};
