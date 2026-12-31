import { parseUserAgent } from '@/utils/brand';
import { Card } from '@/components/ui/card';
import { DebugButton } from '../DebugButton';
import { memo } from 'react';
import { useTranslation } from 'react-i18next';
import { parseDeviceTags } from '@/utils/device-tags';
import { DevicePanel, DeviceHandlers } from './DevicePanel';

interface Props {
  room: I.SpyRoom;
  /** Must be stable: the memo below does not compare it. */
  handlers: DeviceHandlers;
}

export const RoomCard = memo(
  ({ room, handlers }: Props) => {
    const { t } = useTranslation();
    const { address, name, group, tags } = room;
    const decodeGroup = decodeURI(group);
    const simpleAddress = address.slice(0, 4);
    const { os, browser } = parseUserAgent(name);
    const title = tags.title?.toString() || '';
    const osName = `${os.name} ${os.version}`.trim();
    const browserName = `${browser.name} ${browser.version}`.trim();
    const device = parseDeviceTags(tags);
    // The dot means online, never tracking. Older devices keep it as it was.
    const offline =
      !!device && !room.connections.some((c) => c.userId === 'Client');

    return (
      <Card className="gap-3 p-4">
        <div className="flex min-w-0 flex-col gap-1">
          <div className="flex items-center gap-2">
            <code className="font-mono text-base font-semibold text-foreground">
              {simpleAddress}
            </code>
            <span className="relative flex size-2 shrink-0" aria-hidden="true">
              {!offline && (
                <span className="absolute inline-flex size-full animate-ping rounded-full bg-success opacity-45" />
              )}
              <span
                className={`relative inline-flex size-2 rounded-full ${
                  offline ? 'border border-muted-foreground' : 'bg-success'
                }`}
              />
            </span>
            {offline ? (
              <span className="text-xs text-muted-foreground">
                {t('devtool.offline')}
              </span>
            ) : (
              <span className="sr-only">
                {t('common.online', { defaultValue: 'online' })}
              </span>
            )}
          </div>
          {title && (
            <p
              className="m-0 truncate text-sm text-muted-foreground"
              title={title}
            >
              {title}
            </p>
          )}
        </div>
        <div className="flex flex-wrap items-center gap-x-3 gap-y-1 text-xs text-muted-foreground">
          <span className="flex min-w-0 items-center gap-1">
            <img
              src={os.logo}
              alt={os.name}
              className="size-4 shrink-0 object-contain"
            />
            <span className="sr-only">
              {t('common.os', { defaultValue: 'OS' })}:
            </span>
            {osName}
          </span>
          <span className="flex min-w-0 items-center gap-1">
            <img
              src={browser.logo}
              alt={browser.name}
              className="size-4 shrink-0 object-contain"
            />
            <span className="sr-only">
              {t('devtool.platform', { defaultValue: 'Platform' })}:
            </span>
            {browserName}
          </span>
          <span className="min-w-0 truncate" title={decodeGroup}>
            <span className="sr-only">
              {t('common.project', { defaultValue: 'Project' })}:
            </span>
            {decodeGroup}
          </span>
        </div>
        {device && (
          <DevicePanel
            room={room}
            tags={device}
            online={!offline}
            handlers={handlers}
          />
        )}
        <DebugButton room={room} />
      </Card>
    );
  },
  ({ room: old }, { room: now }) => {
    if (
      old.name !== now.name ||
      old.group !== now.group ||
      old.address !== now.address ||
      old.useSecret !== now.useSecret ||
      JSON.stringify(old.tags) !== JSON.stringify(now.tags) ||
      old.connections.map((c) => c.userId).join() !==
        now.connections.map((c) => c.userId).join()
    )
      return false;
    return true;
  },
);
