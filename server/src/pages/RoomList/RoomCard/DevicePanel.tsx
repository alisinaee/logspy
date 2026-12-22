import { useState } from 'react';
import { useTranslation } from 'react-i18next';
import { Circle, Save, UserRound, X } from 'lucide-react';
import { Button } from '@/components/ui/button';
import { Spinner } from '@/components/ui/spinner';
import { RecordingTime } from '@/components/device/RecordingTime';
import { SaveRecordingDialog } from '@/components/device/SaveRecordingDialog';
import { TrackingSwitch } from '@/components/device/TrackingSwitch';
import { useDeviceControl } from '@/components/device/useDeviceControl';
import { DeviceTags, describeUser } from '@/utils/device-tags';

export interface DeviceHandlers {
  getSecret: (room: I.SpyRoom) => Promise<string>;
  forgetSecret: (address: string) => void;
  refresh: () => unknown;
}

/** User, tracking and recording controls of a LOGSPY 1.1.0+ device. */
export const DevicePanel = ({
  room,
  tags,
  online,
  handlers,
}: {
  room: I.SpyRoom;
  tags: DeviceTags;
  online: boolean;
  handlers: DeviceHandlers;
}) => {
  const { t } = useTranslation();
  const [saveOpen, setSaveOpen] = useState(false);
  const control = useDeviceControl({
    address: room.address,
    tags,
    getSecret: () => handlers.getSecret(room),
    forgetSecret: () => handlers.forgetSecret(room.address),
    refresh: handlers.refresh,
  });
  const user = describeUser(tags);
  const recordBusy = control.busy === 'record';
  const spinner = <Spinner className="size-4 motion-reduce:animate-none" />;
  const buttonClass = 'flex-1 px-2 text-sm md:h-9';

  return (
    <div className="flex flex-col gap-2 border-t border-border pt-3">
      {(user.name || user.details) && (
        <div
          className="flex min-w-0 items-start gap-2"
          title={[user.name, user.details].filter(Boolean).join('\n')}
        >
          <UserRound
            aria-hidden="true"
            className="mt-0.5 size-4 shrink-0 text-muted-foreground"
          />
          <div className="min-w-0 text-sm">
            <div className="truncate font-medium">
              <span className="sr-only">{t('device.user')}: </span>
              {user.name || t('device.user')}
            </div>
            {user.details && (
              <div className="truncate text-xs text-muted-foreground">
                {user.details}
              </div>
            )}
          </div>
        </div>
      )}
      <div className="flex flex-wrap items-center justify-between gap-x-3">
        <TrackingSwitch control={control} disabled={!online} />
        {control.recordingSince !== null && (
          <RecordingTime since={control.recordingSince} className="text-sm" />
        )}
      </div>
      <div className="flex gap-2">
        {control.recordingSince === null ? (
          <Button
            variant="outline"
            size="touch"
            className={buttonClass}
            disabled={!online}
            aria-busy={recordBusy}
            onClick={() => void control.startRecording()}
          >
            {recordBusy ? spinner : <Circle className="text-destructive" />}
            {t('device.start-recording')}
          </Button>
        ) : (
          <>
            <Button
              variant="outline"
              size="touch"
              className={buttonClass}
              disabled={!online}
              onClick={() => setSaveOpen(true)}
            >
              <Save />
              {t('device.save-recording')}
            </Button>
            <Button
              variant="ghost"
              size="touch"
              className={buttonClass}
              disabled={!online}
              aria-busy={recordBusy}
              onClick={() => void control.cancelRecording()}
            >
              {recordBusy && !saveOpen ? spinner : <X />}
              {t('device.cancel-recording')}
            </Button>
          </>
        )}
      </div>
      <SaveRecordingDialog
        control={control}
        open={saveOpen}
        onOpenChange={setSaveOpen}
      />
    </div>
  );
};
