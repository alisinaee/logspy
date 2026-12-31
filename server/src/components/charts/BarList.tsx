import { useTranslation } from 'react-i18next';
import type { Named } from '@/apis/reports';
import { cn } from '@/lib/utils';

/** Named counts as sleek inline percentage bars, with optional click filter. */
export const BarList = ({
  title,
  items,
  onSelect,
  card = false,
}: {
  title: string;
  items: Named[];
  onSelect?: (name: string) => void;
  card?: boolean;
}) => {
  const { t } = useTranslation();
  const max = Math.max(1, ...items.map((i) => i.count));
  const total = Math.max(
    1,
    items.reduce((sum, i) => sum + i.count, 0),
  );
  return (
    <section
      aria-label={title}
      className={cn(card && 'rounded-xl border border-border/70 bg-card p-4')}
    >
      <h2 className="mb-2.5 text-[13px] font-semibold tracking-tight">
        {title}
      </h2>
      {items.length === 0 ? (
        <p className="text-xs text-muted-foreground">
          {t('reports.no-data', 'No data in this range')}
        </p>
      ) : (
        <ul className="flex flex-col gap-1">
          {items.map((item) => {
            const pct = Math.round((item.count / total) * 100);
            const width = `${Math.max((item.count / max) * 100, item.count ? 2 : 0)}%`;
            const inner = (
              <>
                <span
                  aria-hidden="true"
                  className="pointer-events-none absolute inset-y-0 left-0 rounded-md bg-primary/14 transition-all"
                  style={{ width }}
                />
                <span
                  dir="auto"
                  className="relative z-10 min-w-0 flex-1 truncate text-foreground"
                >
                  {item.name || t('reports.unknown', 'Unknown')}
                </span>
                <span className="relative z-10 shrink-0 text-muted-foreground tabular-nums">
                  {pct}%
                </span>
                <span className="relative z-10 min-w-8 shrink-0 text-right font-medium text-foreground tabular-nums">
                  {item.count.toLocaleString('en-US')}
                </span>
              </>
            );
            return (
              <li key={item.name} className="text-xs">
                {onSelect && item.name ? (
                  <button
                    type="button"
                    onClick={() => onSelect(item.name)}
                    className="relative flex w-full items-center gap-2 overflow-hidden rounded-md px-2.5 py-1.5 text-left transition-colors hover:bg-muted/60 focus-visible:ring-2 focus-visible:ring-ring focus-visible:outline-none"
                  >
                    {inner}
                  </button>
                ) : (
                  <div className="relative flex items-center gap-2 overflow-hidden rounded-md px-2.5 py-1.5">
                    {inner}
                  </div>
                )}
              </li>
            );
          })}
        </ul>
      )}
    </section>
  );
};
