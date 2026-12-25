import { useState } from 'react';
import { useTranslation } from 'react-i18next';
import copy from 'copy-to-clipboard';
import {
  ArrowLeftRight,
  CircleAlert,
  Copy,
  LucideIcon,
  Route,
  ScrollText,
} from 'lucide-react';
import { Button } from '@/components/ui/button';
import type { ReportCrumb, ReportEvent } from '@/apis/reports';
import { message } from '@/utils/message';
import { beforeText, foldStack, safeHttpUrl, statusText } from './issues-model';

const CRUMB_ICONS: Record<ReportCrumb['kind'], LucideIcon> = {
  log: ScrollText,
  route: Route,
  request: ArrowLeftRight,
  error: CircleAlert,
};

const Heading = ({ children }: { children: string }) => (
  <h2 className="mb-2 text-sm font-semibold">{children}</h2>
);

const Stack = ({ stack }: { stack: string }) => {
  const { t } = useTranslation();
  const [open, setOpen] = useState<Set<number>>(new Set());
  return (
    <section>
      <div className="mb-2 flex items-center justify-between gap-2">
        <h2 className="text-sm font-semibold">
          {t('reports.event.stack', 'Stack')}
        </h2>
        <Button
          variant="ghost"
          className="h-11 md:h-7"
          onClick={() => {
            if (copy(stack)) {
              message.success(String(t('common.copied', 'Copied')));
            }
          }}
        >
          <Copy />
          {t('reports.event.copy-stack', 'Copy stack')}
        </Button>
      </div>
      <div
        dir="ltr"
        className="rounded-lg border border-border/40 bg-card p-2 font-mono text-xs leading-5"
      >
        {foldStack(stack).map((group, i) =>
          group.framework && !open.has(i) ? (
            <button
              key={i}
              type="button"
              aria-expanded={false}
              className="flex min-h-11 w-full items-center rounded-sm text-left text-muted-foreground outline-none hover:underline focus-visible:ring-2 focus-visible:ring-ring md:min-h-6"
              onClick={() => setOpen(new Set(open).add(i))}
            >
              {group.lines.length === 1
                ? t('reports.event.frame', '1 framework frame')
                : t('reports.event.frames', '{{n}} framework frames', {
                    n: group.lines.length,
                  })}
            </button>
          ) : (
            group.lines.map((line: string, j: number) => (
              <div
                key={`${i}-${j}`}
                className={`break-all whitespace-pre-wrap ${
                  group.framework
                    ? 'text-muted-foreground'
                    : 'font-semibold text-foreground'
                }`}
              >
                {line}
              </div>
            ))
          ),
        )}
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
    <section>
      <Heading>{String(t('reports.event.request', 'Request'))}</Heading>
      <dl className="grid grid-cols-[auto_minmax(0,1fr)] gap-x-4 gap-y-1 text-sm">
        {facts.map(([label, value]) => (
          <div key={label} className="contents">
            <dt className="text-muted-foreground">{label}</dt>
            <dd className="break-words">{value}</dd>
          </div>
        ))}
        <dt className="text-muted-foreground">URL</dt>
        <dd dir="ltr" className="font-mono text-xs leading-5 break-all">
          {href ? (
            <a
              href={href}
              target="_blank"
              rel="noreferrer noopener"
              className="text-primary-text underline"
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
    <section>
      <Heading>
        {String(t('reports.event.before', 'What happened before'))}
      </Heading>
      {crumbs.length === 0 ? (
        <p className="text-sm text-muted-foreground">
          {t('reports.event.no-steps', 'No steps came with this event.')}
        </p>
      ) : (
        <ol className="divide-y divide-border/40">
          {crumbs.map((crumb, i) => {
            const Icon = CRUMB_ICONS[crumb.kind] || ScrollText;
            const tone = {
              error: 'text-destructive',
              warn: 'text-warning',
              info: 'text-muted-foreground',
            }[crumb.level];
            return (
              <li key={i} className="flex gap-2 py-1.5">
                <Icon
                  aria-hidden="true"
                  className={`mt-0.5 size-4 shrink-0 ${tone || ''}`}
                />
                <span className="sr-only">
                  {crumb.kind} {crumb.level}
                </span>
                <span className="w-24 shrink-0 text-xs leading-5 text-muted-foreground tabular-nums">
                  {beforeText(crumb.time, event.time)}
                </span>
                <span
                  dir="auto"
                  className="min-w-0 flex-1 font-mono text-xs leading-5 break-all whitespace-pre-wrap"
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
    <>
      <section>
        <Heading>{String(t('reports.event.message', 'Message'))}</Heading>
        <pre
          dir="auto"
          className="max-h-60 overflow-auto rounded-lg border border-border/40 bg-card p-2 text-xs leading-5 break-all whitespace-pre-wrap"
        >
          {event.message}
        </pre>
        {event.route && (
          <p className="mt-1 text-xs break-all text-muted-foreground">
            {t('reports.event.screen', 'Screen')}: {event.route}
          </p>
        )}
      </section>
      {event.stack && <Stack key={event.id} stack={event.stack} />}
      {event.request && <RequestFacts request={event.request} />}
      <Timeline event={event} />
    </>
  );
};
