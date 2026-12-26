import { useState } from 'react';
import { useTranslation } from 'react-i18next';
import { Camera, ChevronDown, Circle, Download, Save, X, Zap } from 'lucide-react';
import { RecordingTime } from '@/components/device/RecordingTime';
import { TrackingSwitch } from '@/components/device/TrackingSwitch';
import { Button } from '@/components/ui/button';
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from '@/components/ui/dialog';
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuTrigger,
} from '@/components/ui/dropdown-menu';
import { Spinner } from '@/components/ui/spinner';
import { useDevice } from './device-context';

/** In the header on wide screens, in a row of its own below it elsewhere. */
export const DeviceToolbar = ({ row = false }: { row?: boolean }) => {
  const { t } = useTranslation();
  const device = useDevice();
  const [shot, setShot] = useState<string | null>(null);
  if (!device) return null;
  const { control, tags, openSave } = device;
  const busy = control.busy === 'record';
  const recording = control.recordingSince !== null;
  const touch = row ? 'min-h-11 md:min-h-9' : '';
  const spinner = <Spinner className="size-4 motion-reduce:animate-none" />;

  const handleScreenshot = async () => {
    const dataUrl = await control.takeScreenshot();
    if (dataUrl) setShot(dataUrl);
  };

  return (
    <div
      className={
        row
          ? 'flex shrink-0 items-center gap-2 border-b border-border bg-background px-3 py-1'
          : 'flex shrink-0 items-center gap-2'
      }
    >
      <TrackingSwitch
        control={control}
        className={row ? 'mr-auto' : 'mr-1'}
        hideText={row && recording ? 'max-sm:sr-only' : undefined}
      />
      {control.recordingSince === null ? (
        <Button
          variant="outline"
          className={touch}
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
          <Button
            variant="outline"
            className={touch}
            aria-label={t('device.save-recording') as string}
            onClick={openSave}
          >
            <Save />
            {t(row ? 'device.save' : 'device.save-recording')}
          </Button>
          <Button
            variant="ghost"
            size={row ? 'icon-touch' : 'icon'}
            className={row ? 'md:size-9' : ''}
            aria-busy={busy}
            aria-label={t('device.cancel-recording') as string}
            title={t('device.cancel-recording') as string}
            onClick={() => void control.cancelRecording()}
          >
            {busy ? spinner : <X />}
          </Button>
        </>
      )}
      <Button
        variant="outline"
        size={row ? 'icon-touch' : 'icon'}
        className={row ? 'md:size-9' : ''}
        disabled={!!control.busy}
        aria-label={String(t('device.screenshot', { defaultValue: 'Screenshot' }))}
        title={String(t('device.screenshot', { defaultValue: 'Screenshot' }))}
        onClick={() => void handleScreenshot()}
      >
        <Camera />
      </Button>
      {tags.actions.length > 0 && (
        <DropdownMenu>
          <DropdownMenuTrigger
            render={
              <Button
                variant="outline"
                className={touch}
                aria-label={t('device.actions') as string}
                aria-busy={control.busy === 'action'}
              />
            }
          >
            {control.busy === 'action' ? spinner : <Zap />}
            <span className={row && recording ? 'max-sm:sr-only' : ''}>
              {t('device.actions')}
            </span>
            <ChevronDown className={row ? 'max-sm:hidden' : ''} />
          </DropdownMenuTrigger>
          <DropdownMenuContent align="end" className="w-auto min-w-48 max-w-72">
            {tags.actions.map((name) => (
              <DropdownMenuItem
                key={name}
                className={row ? 'min-h-11 px-3 md:min-h-8' : 'min-h-8 px-3'}
                disabled={!!control.busy}
                onClick={() => void control.runAction(name)}
              >
                <span className="truncate">{name}</span>
              </DropdownMenuItem>
            ))}
          </DropdownMenuContent>
        </DropdownMenu>
      )}
      <Dialog open={shot !== null} onOpenChange={(open) => !open && setShot(null)}>
        <DialogContent className="max-w-3xl">
          <DialogHeader>
            <DialogTitle>Device screenshot</DialogTitle>
            <DialogDescription>
              Captured live from the device with LogSpyMask applied.
            </DialogDescription>
          </DialogHeader>
          {shot && (
            <div className="flex max-h-[65vh] items-center justify-center overflow-auto rounded border border-border bg-muted/30 p-2">
              <img src={shot} alt="Device screenshot" className="max-h-[60vh] object-contain" />
            </div>
          )}
          <DialogFooter>
            <Button variant="outline" onClick={() => setShot(null)}>
              Close
            </Button>
            {shot && (
              <Button
                nativeButton={false}
                render={
                  <a href={shot} download={`logspy-screenshot-${Date.now()}.png`} />
                }
              >
                <Download />
                Download PNG
              </Button>
            )}
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </div>
  );
};
