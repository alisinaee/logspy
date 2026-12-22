import { useTranslation } from 'react-i18next';
import { ChevronDown, Circle, Play, Save, X, Zap } from 'lucide-react';
import { RecordingTime } from '@/components/device/RecordingTime';
import { TrackingSwitch } from '@/components/device/TrackingSwitch';
import { Button } from '@/components/ui/button';
import {
  DropdownMenu,
  DropdownMenuCheckboxItem,
  DropdownMenuContent,
  DropdownMenuGroup,
  DropdownMenuItem,
  DropdownMenuLabel,
  DropdownMenuSeparator,
  DropdownMenuTrigger,
} from '@/components/ui/dropdown-menu';
import { Spinner } from '@/components/ui/spinner';
import { useDevice } from './device-context';

/** Header controls on wide screens. */
export const DeviceToolbar = () => {
  const { t } = useTranslation();
  const device = useDevice();
  if (!device) return null;
  const { control, tags, openSave } = device;
  const busy = control.busy === 'record';
  const spinner = <Spinner className="size-4 motion-reduce:animate-none" />;

  return (
    <div className="flex shrink-0 items-center gap-2">
      <TrackingSwitch control={control} className="mr-1" />
      {control.recordingSince === null ? (
        <Button
          variant="outline"
          aria-busy={busy}
          title={t('device.start-recording') as string}
          onClick={() => void control.startRecording()}
        >
          {busy ? spinner : <Circle className="text-destructive" />}
          {t('device.record')}
        </Button>
      ) : (
        <>
          <RecordingTime since={control.recordingSince} className="text-xs" />
          <Button variant="outline" onClick={openSave}>
            <Save />
            {t('device.save-recording')}
          </Button>
          <Button
            variant="ghost"
            size="icon"
            aria-busy={busy}
            aria-label={t('device.cancel-recording') as string}
            title={t('device.cancel-recording') as string}
            onClick={() => void control.cancelRecording()}
          >
            {busy ? spinner : <X />}
          </Button>
        </>
      )}
      {tags.actions.length > 0 && (
        <DropdownMenu>
          <DropdownMenuTrigger
            render={
              <Button variant="outline" aria-busy={control.busy === 'action'} />
            }
          >
            {control.busy === 'action' ? spinner : <Zap />}
            {t('device.actions')}
            <ChevronDown />
          </DropdownMenuTrigger>
          <DropdownMenuContent align="end" className="w-auto min-w-48 max-w-72">
            {tags.actions.map((name) => (
              <DropdownMenuItem
                key={name}
                className="min-h-8 px-3"
                disabled={!!control.busy}
                onClick={() => void control.runAction(name)}
              >
                <span className="truncate">{name}</span>
              </DropdownMenuItem>
            ))}
          </DropdownMenuContent>
        </DropdownMenu>
      )}
    </div>
  );
};

const item = 'min-h-[44px] gap-3 px-3';

/** The same controls inside the overflow menu on narrow screens. */
export const DeviceMenuItems = () => {
  const { t } = useTranslation();
  const device = useDevice();
  if (!device) return null;
  const { control, tags, openSave } = device;
  const disabled = !!control.busy;

  return (
    <>
      <DropdownMenuCheckboxItem
        className={item}
        checked={control.tracking}
        disabled={disabled}
        onCheckedChange={(on) => void control.setTracking(on)}
      >
        <Play />
        {t(control.tracking ? 'device.tracking' : 'device.not-tracking')}
      </DropdownMenuCheckboxItem>
      {control.recordingSince === null ? (
        <DropdownMenuItem
          className={item}
          disabled={disabled}
          onClick={() => void control.startRecording()}
        >
          <Circle className="text-destructive" />
          {t('device.start-recording')}
        </DropdownMenuItem>
      ) : (
        <>
          <DropdownMenuItem className={item} onClick={openSave}>
            <Save />
            {t('device.save-recording')}
          </DropdownMenuItem>
          <DropdownMenuItem
            className={item}
            disabled={disabled}
            onClick={() => void control.cancelRecording()}
          >
            <X />
            {t('device.cancel-recording')}
          </DropdownMenuItem>
        </>
      )}
      {tags.actions.length > 0 && (
        <DropdownMenuGroup>
          <DropdownMenuSeparator />
          <DropdownMenuLabel className="px-3">
            {t('device.app-actions')}
          </DropdownMenuLabel>
          {tags.actions.map((name) => (
            <DropdownMenuItem
              key={name}
              className={item}
              disabled={disabled}
              onClick={() => void control.runAction(name)}
            >
              <Zap />
              <span className="truncate">{name}</span>
            </DropdownMenuItem>
          ))}
        </DropdownMenuGroup>
      )}
      <DropdownMenuSeparator />
    </>
  );
};

/** State line under the device id on narrow screens. */
export const DeviceState = () => {
  const { t } = useTranslation();
  const device = useDevice();
  if (!device) return null;
  const { control } = device;
  if (control.recordingSince !== null) {
    return (
      <RecordingTime
        since={control.recordingSince}
        className="mr-1.5 text-xs"
      />
    );
  }
  return (
    <span className="mr-1.5 font-medium text-foreground">
      {t(control.tracking ? 'device.tracking' : 'device.not-tracking')} ·
    </span>
  );
};
