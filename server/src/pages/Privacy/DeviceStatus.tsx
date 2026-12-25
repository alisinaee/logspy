import { useRequest } from 'ahooks';
import { useTranslation } from 'react-i18next';
import { getSpyRoom } from '@/apis';
import { Button } from '@/components/ui/button';
import { Card } from '@/components/ui/card';
import { Skeleton } from '@/components/ui/skeleton';
import { deviceIdentity } from '@/utils/device-tags';
import { groupDevices } from './policy';

const GROUPS = ['current', 'older', 'unsupported'] as const;

const DOT = {
  current: 'bg-success',
  older: 'bg-warning',
  unsupported: 'bg-destructive',
};

/** Which devices that are online now have the saved rules. */
export const DeviceStatus = ({ version }: { version: number }) => {
  const { t } = useTranslation('translation', { keyPrefix: 'privacy' });
  const { t: common } = useTranslation();
  const { data, error, refresh } = useRequest(
    async () => {
      const res = await getSpyRoom();
      if (!res?.success) throw new Error(res?.message);
      return res.data || [];
    },
    { pollingInterval: 5000, pollingWhenHidden: false },
  );
  const groups = data && groupDevices(data, version);
  const count = groups
    ? GROUPS.reduce((sum, key) => sum + groups[key].length, 0)
    : 0;

  const renderBody = () => {
    if (error) {
      return (
        <div className="flex items-center justify-between gap-2">
          <p role="alert" className="m-0 text-sm text-destructive">
            {t('devices-failed')}
          </p>
          <Button variant="outline" size="touch" onClick={refresh}>
            {common('common.retry', { defaultValue: 'Retry' })}
          </Button>
        </div>
      );
    }
    if (!groups) return <Skeleton className="h-11 w-full" />;
    if (!count) {
      return (
        <p className="m-0 text-sm text-muted-foreground">{t('devices-none')}</p>
      );
    }
    return GROUPS.filter((key) => groups[key].length).map((key) => (
      <div key={key}>
        <h3 className="m-0 flex items-center gap-2 text-sm font-medium">
          <span
            aria-hidden="true"
            className={`size-2 shrink-0 rounded-full ${DOT[key]}`}
          />
          {t(`devices-${key}`)} ({groups[key].length})
        </h3>
        <ul className="m-0 mt-1 list-none space-y-1 p-0 pl-4 text-sm text-muted-foreground">
          {groups[key].map((room) => {
            const { app, user } = deviceIdentity(room.tags);
            return (
              <li key={room.address} className="break-words">
                <code className="font-mono text-foreground">
                  {room.address.slice(0, 4)}
                </code>{' '}
                {[app, user].filter(Boolean).join(' · ')}
              </li>
            );
          })}
        </ul>
      </div>
    ));
  };

  return (
    <Card className="gap-3 p-4">
      <h2 className="m-0 text-base font-semibold">{t('devices')}</h2>
      {renderBody()}
    </Card>
  );
};
