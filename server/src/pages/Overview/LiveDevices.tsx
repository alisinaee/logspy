import { Link } from 'react-router-dom';
import { useTranslation } from 'react-i18next';
import { Skeleton } from '@/components/ui/skeleton';
import { Button } from '@/components/ui/button';
import { parseUserAgent } from '@/utils/brand';
import { DebugButton } from '../RoomList/DebugButton';

const SHOWN = 5;

export const LiveDevices = ({
  rooms,
  error,
  onRetry,
}: {
  rooms?: I.SpyRoom[];
  error?: Error;
  onRetry: () => void;
}) => {
  const { t } = useTranslation();
  const title = String(t('reports.overview.live-list', 'Live devices'));

  const body = () => {
    if (!rooms && error) {
      return (
        <div className="flex items-center gap-3 text-sm text-muted-foreground">
          {t('reports.overview.live-failed', 'Could not load devices')}
          <Button variant="outline" size="sm" onClick={onRetry}>
            {t('common.retry', 'Retry')}
          </Button>
        </div>
      );
    }
    if (!rooms) return <Skeleton className="h-11 w-full" />;
    if (rooms.length === 0) {
      return (
        <p className="text-xs text-muted-foreground">
          {t('reports.overview.no-live', 'No device is connected right now.')}
        </p>
      );
    }
    return (
      <ul className="divide-y divide-border/50">
        {rooms.slice(0, SHOWN).map((room) => {
          const { os } = parseUserAgent(room.name);
          return (
            <li
              key={room.address}
              className="flex items-center gap-3 py-2.5 first:pt-1 last:pb-1"
            >
              <span className="relative flex size-2 shrink-0">
                <span className="absolute inline-flex size-full animate-ping rounded-full bg-success opacity-50" />
                <span className="relative inline-flex size-2 rounded-full bg-success" />
              </span>
              <img src={os.logo} alt="" className="size-4 shrink-0" />
              <div className="min-w-0 flex-1">
                <div dir="auto" className="truncate text-[13px] font-medium">
                  {String(room.tags?.title || room.address.slice(0, 4))}
                </div>
                <div className="truncate text-xs text-muted-foreground">
                  <code className="font-mono">{room.address.slice(0, 4)}</code>
                  {' · '}
                  {os.name}
                </div>
              </div>
              <div className="w-24 shrink-0">
                <DebugButton room={room} />
              </div>
            </li>
          );
        })}
      </ul>
    );
  };

  return (
    <section
      aria-label={title}
      className="rounded-xl border border-border/70 bg-card p-4"
    >
      <div className="mb-2 flex items-center justify-between gap-2">
        <h2 className="text-[13px] font-semibold tracking-tight">{title}</h2>
        <Link
          to="/room-list"
          className="text-xs font-medium text-primary-text hover:underline"
        >
          {t('reports.overview.all-devices', 'All devices')}
        </Link>
      </div>
      {body()}
    </section>
  );
};
