import { ReactNode } from 'react';
import { useTranslation } from 'react-i18next';
import { Camera, CircleAlert } from 'lucide-react';
import { Badge } from '@/components/ui/badge';
import { Button } from '@/components/ui/button';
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
import { cn } from '@/lib/utils';
import type { Issue, ReportRange } from '@/apis/reports';
import { formatAbsolute } from '@/utils/clock';
import { isNew, RANGES, relativeTime } from './issues-model';

/** Refresh every 10 s while the page is visible. */
export const POLL = { pollingInterval: 10000, pollingWhenHidden: false };

export const FilterSelect = ({
  label,
  value,
  options,
  onChange,
  className,
}: {
  label: string;
  value: string;
  options: Array<{ value: string; label: string }>;
  onChange: (value: string) => void;
  className?: string;
}) => (
  <Select
    items={options}
    value={value || 'all'}
    onValueChange={(v) => onChange(!v || v === 'all' ? '' : String(v))}
  >
    <SelectTrigger
      aria-label={label}
      className={cn('h-11 max-w-48 min-w-0 md:h-8', className)}
    >
      <SelectValue />
    </SelectTrigger>
    <SelectContent alignItemWithTrigger={false}>
      {options.map((o) => (
        <SelectItem key={o.value || 'all'} value={o.value || 'all'}>
          {o.label}
        </SelectItem>
      ))}
    </SelectContent>
  </Select>
);

/** "All X" plus the names, keeping the chosen one even when it left the list. */
export const namedOptions = (all: string, names: string[], chosen: string) => [
  { value: 'all', label: all },
  ...[...new Set([...names, chosen])]
    .filter((n) => n && n !== 'all')
    .map((n) => ({ value: n, label: n })),
];

export const useRangeLabels = (): Record<ReportRange, string> => {
  const { t } = useTranslation();
  return {
    '24h': String(t('reports.range.24h', '24 hours')),
    '7d': String(t('reports.range.7d', '7 days')),
    '30d': String(t('reports.range.30d', '30 days')),
  };
};

export const RangeSwitch = ({
  value,
  onChange,
}: {
  value: ReportRange;
  onChange: (range: ReportRange) => void;
}) => {
  const { t } = useTranslation();
  const labels = useRangeLabels();
  return (
    <div
      role="group"
      aria-label={String(t('reports.range.label', 'Time range'))}
      className="flex gap-0.5 rounded-lg bg-muted p-0.5"
    >
      {(RANGES as ReportRange[]).map((range) => (
        <Button
          key={range}
          variant="ghost"
          className={cn(
            'h-11 md:h-7',
            value === range
              ? 'bg-background text-foreground'
              : 'text-muted-foreground',
          )}
          aria-pressed={value === range}
          aria-label={labels[range]}
          onClick={() => onChange(range)}
        >
          <span className="md:hidden">{range}</span>
          <span className="hidden md:inline">{labels[range]}</span>
        </Button>
      ))}
    </div>
  );
};

export const When = ({ time }: { time: number }) => {
  const { i18n } = useTranslation();
  return (
    <time
      dateTime={new Date(time).toISOString()}
      title={formatAbsolute(time)}
      className="whitespace-nowrap"
    >
      {relativeTime(time, Date.now(), i18n.language)}
    </time>
  );
};

export const IssueLabels = ({ issue }: { issue: Issue }) => {
  const { t } = useTranslation();
  return (
    <>
      {isNew(issue, Date.now()) && (
        <Badge variant="outline" className="border-info/50 text-info">
          {t('reports.label.new', 'New')}
        </Badge>
      )}
      {issue.regressed && (
        <Badge variant="outline" className="border-warning/50 text-warning">
          {t('reports.label.regressed', 'Came back')}
        </Badge>
      )}
      {issue.status !== 'open' && (
        <Badge variant="secondary">
          {issue.status === 'resolved'
            ? t('reports.status.resolved', 'Resolved')
            : t('reports.status.ignored', 'Ignored')}
        </Badge>
      )}
      {(issue.screenshots ?? 0) > 0 && (
        <Badge variant="outline" className="gap-1 tabular-nums">
          <Camera className="size-3" />
          {issue.screenshots}
        </Badge>
      )}
      {issue.sample && (
        <Badge variant="secondary">
          {t('reports.label.sample', 'Sample data')}
        </Badge>
      )}
    </>
  );
};

export const State = ({
  title,
  description,
  error,
  children,
}: {
  title: string;
  description?: ReactNode;
  error?: boolean;
  children?: ReactNode;
}) => (
  <Empty className="border-0" role={error ? 'alert' : undefined}>
    <EmptyHeader>
      {error && (
        <EmptyMedia variant="icon">
          <CircleAlert className="text-destructive" />
        </EmptyMedia>
      )}
      <EmptyTitle>{title}</EmptyTitle>
      {description && <EmptyDescription>{description}</EmptyDescription>}
    </EmptyHeader>
    {children && <EmptyContent>{children}</EmptyContent>}
  </Empty>
);

export const RetryButton = ({ onClick }: { onClick: () => void }) => {
  const { t } = useTranslation();
  return (
    <Button
      variant="outline"
      size="touch"
      className="md:h-9 md:text-sm"
      onClick={onClick}
    >
      {t('common.retry', 'Retry')}
    </Button>
  );
};

/** Shown over data that is still there when a refresh fails. */
export const Stale = ({ onRetry }: { onRetry: () => void }) => {
  const { t } = useTranslation();
  return (
    <div role="status" className="flex items-center gap-3 text-sm">
      <span className="text-warning">
        {t('reports.stale', 'Could not refresh. Showing the last data.')}
      </span>
      <RetryButton onClick={onRetry} />
    </div>
  );
};
