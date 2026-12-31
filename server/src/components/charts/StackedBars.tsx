import { KeyboardEvent, useRef, useState } from 'react';
import { useTranslation } from 'react-i18next';
import { Button } from '@/components/ui/button';
import {
  Table,
  TableBody,
  TableCell,
  TableHead,
  TableHeader,
  TableRow,
} from '@/components/ui/table';
import type { ReportRange } from '@/apis/reports';
import { bucketLabel, niceScale, timeTicks } from './chart-model';

export interface BarSeries {
  key: string;
  label: string;
  color: string;
}

export type BarPoint = { t: number } & Record<string, number>;

/**
 * Stacked bars over time, in plain HTML. Each bar is reachable with the arrow
 * keys and shows the same readout on focus as on hover.
 */
export const StackedBars = ({
  title,
  data,
  series,
  range,
  compact,
}: {
  title: string;
  data: BarPoint[];
  series: BarSeries[];
  range: ReportRange;
  /** A short plot, about 120 px. */
  compact?: boolean;
}) => {
  const { t } = useTranslation();
  const [active, setActive] = useState<number | null>(null);
  const [cursor, setCursor] = useState(0);
  const [asTable, setAsTable] = useState(false);
  const bars = useRef<Array<HTMLButtonElement | null>>([]);

  const total = (point: BarPoint) =>
    series.reduce((sum, s) => sum + (point[s.key] || 0), 0);
  const scale = niceScale(Math.max(0, ...data.map(total)));
  const ticks = timeTicks(
    data.map((d) => d.t),
    range,
  );
  const current = Math.min(cursor, data.length - 1);
  const height = compact ? 'h-[120px]' : 'h-44';

  const onKeyDown = (event: KeyboardEvent) => {
    const moves: Record<string, number> = {
      ArrowLeft: current - 1,
      ArrowRight: current + 1,
      Home: 0,
      End: data.length - 1,
    };
    if (event.key === 'Escape') setActive(null);
    if (!(event.key in moves)) return;
    event.preventDefault();
    const next = Math.max(0, Math.min(data.length - 1, moves[event.key]));
    setCursor(next);
    bars.current[next]?.focus();
  };

  const point = active === null ? null : data[active];
  const at = active === null ? 0 : ((active + 0.5) / data.length) * 100;

  return (
    <section
      aria-label={title}
      className="min-w-0 rounded-xl border border-border/70 bg-card p-4"
    >
      <div className="flex flex-wrap items-center gap-x-4 gap-y-1">
        <h2 className="mr-auto text-[13px] font-semibold tracking-tight">
          {title}
        </h2>
        <ul className="flex flex-wrap gap-x-3 text-xs text-muted-foreground">
          {(series.length > 1 ? series : []).map((s) => (
            <li key={s.key} className="flex items-center gap-1.5">
              <span
                aria-hidden="true"
                className="size-2.5 rounded-[2px]"
                style={{ background: s.color }}
              />
              {s.label}
            </li>
          ))}
        </ul>
        <Button
          variant="ghost"
          size="sm"
          className="h-11 text-muted-foreground md:h-7"
          aria-pressed={asTable}
          onClick={() => setAsTable((v) => !v)}
        >
          {asTable
            ? t('reports.chart.as-chart', 'Show as chart')
            : t('reports.chart.as-table', 'Show as table')}
        </Button>
      </div>

      {asTable ? (
        <div
          className="mt-2 max-h-60 overflow-auto"
          tabIndex={0}
          role="region"
          aria-label={title}
        >
          <Table className="tabular-nums">
            <TableHeader>
              <TableRow>
                <TableHead>{t('reports.chart.time', 'Time')}</TableHead>
                {series.map((s) => (
                  <TableHead key={s.key} className="text-right">
                    {s.label}
                  </TableHead>
                ))}
              </TableRow>
            </TableHeader>
            <TableBody>
              {data.map((d) => (
                <TableRow key={d.t}>
                  <TableCell>{bucketLabel(d.t, range)}</TableCell>
                  {series.map((s) => (
                    <TableCell key={s.key} className="text-right">
                      {d[s.key] || 0}
                    </TableCell>
                  ))}
                </TableRow>
              ))}
            </TableBody>
          </Table>
        </div>
      ) : (
        <div className="mt-3 flex gap-2">
          <div
            aria-hidden="true"
            className={`relative ${height} w-8 shrink-0 text-right text-[11px] text-muted-foreground tabular-nums`}
          >
            {(compact ? [0, scale.max] : scale.ticks).map((tick) => (
              <span
                key={tick}
                className="absolute right-0 translate-y-1/2"
                style={{ bottom: `${(tick / scale.max) * 100}%` }}
              >
                {tick >= 10000 ? `${tick / 1000}K` : tick}
              </span>
            ))}
          </div>
          <div className="min-w-0 flex-1">
            <div className={`relative ${height}`}>
              {scale.ticks.map((tick) => (
                <div
                  key={tick}
                  aria-hidden="true"
                  className="absolute inset-x-0 h-px bg-border/30"
                  style={{ bottom: `${(tick / scale.max) * 100}%` }}
                />
              ))}
              <div
                className="absolute inset-0 flex"
                onKeyDown={onKeyDown}
                onPointerLeave={() => setActive(null)}
              >
                {data.map((d, i) => (
                  <button
                    key={d.t}
                    ref={(el) => {
                      bars.current[i] = el;
                    }}
                    type="button"
                    tabIndex={i === current ? 0 : -1}
                    aria-label={`${bucketLabel(d.t, range)}: ${series
                      .map((s) => `${d[s.key] || 0} ${s.label}`)
                      .join(', ')}`}
                    onFocus={() => {
                      setActive(i);
                      setCursor(i);
                    }}
                    onBlur={() => setActive(null)}
                    onPointerEnter={() => setActive(i)}
                    className="flex h-full min-w-0 flex-1 flex-col-reverse items-center gap-[2px] rounded-t px-px outline-none hover:bg-muted/40 focus-visible:bg-muted/60 focus-visible:ring-2 focus-visible:ring-ring"
                  >
                    {series
                      .filter((s) => d[s.key] > 0)
                      .map((s, index, shown) => (
                        <span
                          key={s.key}
                          className={`w-full max-w-3.5 transition-opacity ${
                            index === shown.length - 1 ? 'rounded-t-[3px]' : ''
                          }`}
                          style={{
                            height: `${(d[s.key] / scale.max) * 100}%`,
                            minHeight: 2,
                            background: s.color,
                          }}
                        />
                      ))}
                  </button>
                ))}
              </div>
              {point && (
                <div
                  aria-hidden="true"
                  className="pointer-events-none absolute top-0 z-10 rounded-lg border border-border bg-popover px-2.5 py-1.5 text-xs whitespace-nowrap shadow-lg"
                  style={{ left: `${at}%`, transform: `translateX(-${at}%)` }}
                >
                  <div className="text-muted-foreground">
                    {bucketLabel(point.t, range)}
                  </div>
                  {series.map((s) => (
                    <div key={s.key} className="flex items-center gap-1.5">
                      <span
                        className="h-0.5 w-3"
                        style={{ background: s.color }}
                      />
                      <strong className="tabular-nums">
                        {point[s.key] || 0}
                      </strong>
                      <span className="text-muted-foreground">{s.label}</span>
                    </div>
                  ))}
                </div>
              )}
            </div>
            <div
              aria-hidden="true"
              className="relative mt-1 h-4 text-[11px] text-muted-foreground tabular-nums"
            >
              {ticks.map((tick: { index: number; label: string }) => {
                const pos = ((tick.index + 0.5) / data.length) * 100;
                return (
                  <span
                    key={tick.index}
                    className="absolute whitespace-nowrap max-sm:even:hidden"
                    style={{
                      left: `${pos}%`,
                      transform: `translateX(-${pos}%)`,
                    }}
                  >
                    {tick.label}
                  </span>
                );
              })}
            </div>
          </div>
        </div>
      )}
    </section>
  );
};
