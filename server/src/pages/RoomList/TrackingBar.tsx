import { useState } from 'react';
import { useTranslation } from 'react-i18next';
import { Check, Pause, Play } from 'lucide-react';
import { Button } from '@/components/ui/button';
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from '@/components/ui/dialog';
import { Spinner } from '@/components/ui/spinner';
import { sendDeviceCommand } from '@/utils/device-command';
import { parseDeviceTags } from '@/utils/device-tags';
import { message } from '@/utils/message';
import type { DeviceHandlers } from './RoomCard/DevicePanel';

export const STATE_FILTERS = ['all', 'on', 'off', 'recording'] as const;
export type StateFilter = (typeof STATE_FILTERS)[number];

export const matchesState = (room: I.SpyRoom, filter: StateFilter) => {
  if (filter === 'all') return true;
  const tags = parseDeviceTags(room.tags);
  if (!tags) return false;
  if (filter === 'recording') return tags.recordingSince !== null;
  return tags.tracking === (filter === 'on');
};

const PARALLEL = 5;

const runPool = async <T,>(items: T[], run: (item: T) => Promise<unknown>) => {
  const queue = [...items];
  let failed = 0;
  const worker = async () => {
    for (let item = queue.shift(); item; item = queue.shift()) {
      try {
        await run(item);
      } catch (e) {
        failed += 1;
      }
    }
  };
  await Promise.all(Array.from({ length: PARALLEL }, worker));
  return failed;
};

/** Online devices that can be switched and are not already there. */
const targetsFor = (rooms: I.SpyRoom[], on: boolean) =>
  rooms.filter((room) => {
    const tags = parseDeviceTags(room.tags);
    return (
      !!tags &&
      tags.tracking !== on &&
      room.connections.some((c) => c.userId === 'Client')
    );
  });

export const TrackingBar = ({
  rooms,
  filter,
  onFilter,
  handlers,
}: {
  rooms: I.SpyRoom[];
  filter: StateFilter;
  onFilter: (filter: StateFilter) => void;
  handlers: DeviceHandlers;
}) => {
  const { t } = useTranslation();
  const [confirm, setConfirm] = useState<{
    on: boolean;
    targets: I.SpyRoom[];
  }>();
  const [open, setOpen] = useState(false);
  const [running, setRunning] = useState(false);

  const ask = (on: boolean) => {
    setConfirm({ on, targets: targetsFor(rooms, on) });
    setOpen(true);
  };

  const run = async () => {
    if (!confirm) return;
    const { on, targets } = confirm;
    setOpen(false);
    setRunning(true);
    // Secrets are asked for one at a time, before anything runs.
    const ready: { room: I.SpyRoom; secret: string }[] = [];
    for (const room of targets) {
      try {
        ready.push({ room, secret: await handlers.getSecret(room) });
      } catch (e) {
        /* counted as failed below */
      }
    }
    const failed =
      targets.length -
      ready.length +
      (await runPool(ready, ({ room, secret }) =>
        sendDeviceCommand(
          room.address,
          `/tracking ${on ? 'on' : 'off'}`,
          secret,
        ),
      ));
    await handlers.refresh();
    window.setTimeout(handlers.refresh, 700);
    setRunning(false);

    const done = String(
      t(on ? 'device.bulk-started' : 'device.bulk-stopped', {
        count: targets.length - failed,
      }),
    );
    if (failed) {
      message.error(
        `${done} ${t('device.bulk-failed', { count: failed })}`,
        8000,
      );
    } else {
      message.success(done);
    }
  };

  const small = 'px-2 text-sm md:h-8 md:min-h-0 md:px-3';

  return (
    <div className="flex shrink-0 flex-wrap items-center justify-between gap-2 px-3 pt-3">
      <div
        role="group"
        aria-label={t('device.filter-label') as string}
        className="flex flex-wrap gap-1"
      >
        {STATE_FILTERS.map((value) => (
          <Button
            key={value}
            variant={filter === value ? 'secondary' : 'ghost'}
            size="touch"
            className={`${small} gap-1 ${
              filter === value ? '' : 'text-muted-foreground'
            }`}
            aria-pressed={filter === value}
            onClick={() => onFilter(value)}
          >
            {filter === value && <Check />}
            {t(`device.filter.${value}`)}
          </Button>
        ))}
      </div>
      <div className="flex gap-2">
        {[true, false].map((on) => (
          <Button
            key={String(on)}
            variant="outline"
            size="touch"
            className={small}
            disabled={running || targetsFor(rooms, on).length === 0}
            onClick={() => ask(on)}
          >
            {running && confirm?.on === on ? (
              <Spinner className="size-4 motion-reduce:animate-none" />
            ) : on ? (
              <Play />
            ) : (
              <Pause />
            )}
            {t(on ? 'device.track-all' : 'device.stop-all')}
          </Button>
        ))}
      </div>

      <Dialog open={open} onOpenChange={setOpen}>
        <DialogContent className="sm:max-w-sm">
          <DialogHeader>
            <DialogTitle>
              {t(
                confirm?.on
                  ? 'device.bulk-start-title'
                  : 'device.bulk-stop-title',
                { count: confirm?.targets.length ?? 0 },
              )}
            </DialogTitle>
            <DialogDescription>
              {t(
                confirm?.on
                  ? 'device.bulk-start-description'
                  : 'device.bulk-stop-description',
              )}
            </DialogDescription>
          </DialogHeader>
          <DialogFooter>
            <Button
              variant="outline"
              size="touch"
              className="md:h-9 md:text-sm"
              onClick={() => setOpen(false)}
            >
              {t('socket.cancel')}
            </Button>
            <Button size="touch" className="md:h-9 md:text-sm" onClick={run}>
              {t(confirm?.on ? 'device.track-all' : 'device.stop-all')}
            </Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </div>
  );
};
