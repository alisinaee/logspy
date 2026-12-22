import { useTranslation } from 'react-i18next';
import { Switch } from '@/components/ui/switch';
import { Spinner } from '@/components/ui/spinner';
import { cn } from '@/lib/utils';
import type { DeviceControl } from './useDeviceControl';

/** The switch with its state written out. The whole row is the touch target. */
export const TrackingSwitch = ({
  control,
  disabled,
  className,
  hideText,
}: {
  control: DeviceControl;
  disabled?: boolean;
  className?: string;
  /** Class that hides the written state where space is short. */
  hideText?: string;
}) => {
  const { t } = useTranslation();
  const busy = control.busy === 'tracking';
  const state = t(
    control.tracking ? 'device.tracking' : 'device.not-tracking',
  ) as string;

  return (
    <label
      className={cn(
        'flex min-h-11 cursor-pointer items-center gap-2 text-sm md:min-h-9',
        disabled && 'cursor-not-allowed',
        className,
      )}
    >
      <Switch
        checked={control.tracking}
        disabled={disabled}
        readOnly={!!control.busy}
        aria-busy={busy}
        aria-label={
          t('device.tracking-label', {
            id: control.address.slice(0, 4),
          }) as string
        }
        onCheckedChange={(on) => {
          void control.setTracking(on);
        }}
      />
      <span className={cn(control.tracking && 'font-medium', hideText)}>
        {state}
      </span>
      {busy && (
        <Spinner
          className="size-4 motion-reduce:animate-none"
          aria-label={t('device.working') as string}
        />
      )}
    </label>
  );
};
