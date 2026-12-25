import { useTranslation } from 'react-i18next';
import type { Named } from '@/apis/reports';

/** Named counts as plain horizontal bars, the number at the end. */
export const BarList = ({
  title,
  items,
}: {
  title: string;
  items: Named[];
}) => {
  const { t } = useTranslation();
  const max = Math.max(1, ...items.map((i) => i.count));
  return (
    <section aria-label={title}>
      <h2 className="mb-2 text-sm font-semibold">{title}</h2>
      {items.length === 0 ? (
        <p className="text-sm text-muted-foreground">
          {t('reports.no-data', 'No data in this range')}
        </p>
      ) : (
        <ul className="flex flex-col gap-2">
          {items.map((item) => (
            <li key={item.name} className="text-xs">
              <div className="flex gap-2">
                <span dir="auto" className="min-w-0 flex-1 truncate">
                  {item.name || t('reports.unknown', 'Unknown')}
                </span>
                <span className="tabular-nums">{item.count}</span>
              </div>
              <div aria-hidden="true" className="mt-1 h-1.5">
                <div
                  className="h-full rounded-r-[4px] bg-muted-foreground/60"
                  style={{
                    width: `${(item.count / max) * 100}%`,
                    minWidth: item.count ? 2 : 0,
                  }}
                />
              </div>
            </li>
          ))}
        </ul>
      )}
    </section>
  );
};
