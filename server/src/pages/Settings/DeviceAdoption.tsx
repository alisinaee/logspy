import { useState } from 'react';
import { useRequest } from 'ahooks';
import { RefreshCw } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { getSpyRoom } from '@/apis';
import { Button } from '@/components/ui/button';
import { Card } from '@/components/ui/card';
import { Skeleton } from '@/components/ui/skeleton';
import { Spinner } from '@/components/ui/spinner';
import { sendDeviceCommand } from '@/utils/device-command';
import { tryCommand } from '../Lab/try-command';
import { deviceLabel, readSettingsTag, tryBlocker } from './devices-model';
import { groupDevicesBySettings } from './settings-model';

const GROUPS = ['current', 'older', 'trying', 'unsupported'] as const;
type Group = (typeof GROUPS)[number];

const DOT: Record<Group, string> = {
  current: 'bg-success',
  older: 'bg-warning',
  trying: 'bg-info',
  unsupported: 'bg-destructive',
};

interface DeviceRowProps {
  room: I.SpyRoom;
  group: Group;
  busy: boolean;
  onStop: (room: I.SpyRoom) => void;
}

const DeviceRow = ({ room, group, busy, onStop }: DeviceRowProps) => {
  const { t } = useTranslation();
  const { version } = readSettingsTag(room.tags?.settings);
  return (
    <li className="flex flex-wrap items-center justify-between gap-2">
      <span className="min-w-0 break-words">
        {deviceLabel(room)}
        {version ? ` (v${version})` : ''}
      </span>
      {group === 'trying' && (
        <Button
          type="button"
          variant="outline"
          size="touch"
          // A room with a password is stopped from the Lab, which asks for it.
          disabled={busy || room.useSecret || Boolean(tryBlocker(room))}
          aria-label={String(
            t('settings.devices.stop-on', {
              device: deviceLabel(room),
            }),
          )}
          onClick={() => onStop(room)}
        >
          {t('lab.try.stop')}
        </Button>
      )}
    </li>
  );
};

/** Asks every device that is behind to read the settings again. */
const askDevices = async (rooms: I.SpyRoom[]) => {
  const count = { asked: 0, failed: 0, skipped: 0 };
  await Promise.all(
    rooms.map(async (room) => {
      // No password here, and a device without remote control refuses.
      if (room.useSecret || tryBlocker(room)) {
        count.skipped += 1;
        return;
      }
      try {
        await sendDeviceCommand(room.address, '/settings reload');
        count.asked += 1;
      } catch {
        count.failed += 1;
      }
    }),
  );
  return count;
};

export const DeviceAdoption = ({ version }: { version: number }) => {
  const { t } = useTranslation();
  const [pushing, setPushing] = useState(false);
  const [pushResult, setPushResult] = useState<string | null>(null);

  const { data, error, refresh } = useRequest(
    async () => {
      const res = await getSpyRoom();
      if (!res?.success)
        throw new Error(res?.message || 'Failed to load rooms');
      return res.data || [];
    },
    { pollingInterval: 5000, pollingWhenHidden: false },
  );

  const groups = data
    ? (groupDevicesBySettings(data, version) as Record<Group, I.SpyRoom[]>)
    : null;
  const totalOnline = groups
    ? GROUPS.reduce((sum, key) => sum + groups[key].length, 0)
    : 0;

  const askAgain = async () => {
    if (!groups?.older.length || pushing) return;
    setPushing(true);
    setPushResult(null);
    const count = await askDevices(groups.older);
    setPushResult(t('settings.devices.asked', count));
    setPushing(false);
    refresh();
  };

  const stopTrying = async (room: I.SpyRoom) => {
    setPushing(true);
    setPushResult(null);
    try {
      const reply = await sendDeviceCommand(room.address, tryCommand(null));
      setPushResult(reply.text);
    } catch (e) {
      setPushResult(t('settings.devices.stop-failed'));
    }
    setPushing(false);
    refresh();
  };

  return (
    <Card className="gap-3 border border-border/40 p-4 ring-0">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <div>
          <h2 className="m-0 text-sm font-semibold">
            {t('settings.devices.title')}
          </h2>
          <p className="m-0 text-xs text-muted-foreground">
            {t('settings.devices.intro', { version })}
          </p>
        </div>
        <Button
          type="button"
          variant="outline"
          size="touch"
          disabled={pushing || !groups?.older.length}
          onClick={askAgain}
        >
          {pushing ? <Spinner className="size-4" /> : <RefreshCw />}
          {t('settings.devices.ask-again')}
        </Button>
      </div>

      <p role="status" className="m-0 text-xs text-foreground empty:hidden">
        {pushResult}
      </p>

      {error ? (
        <div className="flex flex-wrap items-center justify-between gap-2">
          <p role="alert" className="m-0 text-sm text-destructive">
            Could not load online devices.
          </p>
          <Button variant="outline" size="touch" onClick={refresh}>
            Retry
          </Button>
        </div>
      ) : !groups ? (
        <Skeleton className="h-16 w-full" />
      ) : totalOnline === 0 ? (
        <p className="m-0 text-sm text-muted-foreground">
          No client devices online right now.
        </p>
      ) : (
        <div className="flex flex-col gap-3">
          {GROUPS.filter((key) => groups[key].length > 0).map((key) => (
            <div key={key}>
              <h3 className="m-0 flex items-center gap-2 text-sm font-medium">
                <span
                  aria-hidden="true"
                  className={`size-2 shrink-0 rounded-full ${DOT[key]}`}
                />
                {t(`settings.devices.${key}`)} ({groups[key].length})
              </h3>
              <ul className="m-0 mt-1 list-none space-y-1 p-0 pl-4 text-xs text-muted-foreground">
                {groups[key].map((room) => (
                  <DeviceRow
                    key={room.address}
                    room={room}
                    group={key}
                    busy={pushing}
                    onStop={stopTrying}
                  />
                ))}
              </ul>
            </div>
          ))}
        </div>
      )}
    </Card>
  );
};
