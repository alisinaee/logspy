import { FormEvent, useEffect, useId, useState } from 'react';
import { useTranslation } from 'react-i18next';
import { useNavigate } from 'react-router-dom';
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
import { Textarea } from '@/components/ui/textarea';
import { toast } from '@/components/ui/toast';
import { DeviceControl, useCommandError } from './useDeviceControl';

export const SaveRecordingDialog = ({
  control,
  open,
  onOpenChange,
}: {
  control: DeviceControl;
  open: boolean;
  onOpenChange: (open: boolean) => void;
}) => {
  const { t } = useTranslation();
  const navigate = useNavigate();
  const errorText = useCommandError();
  const id = useId();
  const [note, setNote] = useState('');
  const [error, setError] = useState('');
  const saving = control.busy === 'record';

  useEffect(() => {
    if (open) setError('');
  }, [open]);

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    if (saving) return;
    if (!note.trim()) {
      setError(String(t('device.note-required')));
      return;
    }
    setError('');
    try {
      const reply = await control.saveRecording(note);
      if (!reply) return;
      setNote('');
      onOpenChange(false);
      toast.add({
        title: reply.text,
        type: 'success',
        timeout: 10000,
        actionProps: {
          children: t('device.open-recordings'),
          className: 'min-h-11 md:min-h-7',
          onClick: () => navigate('/recordings'),
        },
      });
    } catch (err) {
      setError(errorText(err));
    }
  };

  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent className="sm:max-w-md">
        <DialogHeader>
          <DialogTitle>{t('device.save-title')}</DialogTitle>
          <DialogDescription>{t('device.save-description')}</DialogDescription>
        </DialogHeader>
        <form onSubmit={submit} noValidate className="flex flex-col gap-4">
          <div className="flex flex-col gap-2">
            <label htmlFor={id} className="text-sm font-medium">
              {t('device.note')}
            </label>
            <Textarea
              id={id}
              value={note}
              required
              autoFocus
              rows={3}
              onChange={(e) => setNote(e.target.value)}
              aria-invalid={!!error}
              aria-describedby={error ? `${id}-error` : undefined}
              className="text-base md:text-sm"
            />
            {error && (
              <p
                id={`${id}-error`}
                role="alert"
                className="m-0 text-sm text-destructive"
              >
                {error}
              </p>
            )}
          </div>
          <DialogFooter>
            <Button
              type="button"
              variant="outline"
              size="touch"
              className="md:h-9 md:text-sm"
              onClick={() => onOpenChange(false)}
            >
              {t('socket.cancel')}
            </Button>
            <Button
              type="submit"
              size="touch"
              className="md:h-9 md:text-sm"
              aria-busy={saving}
            >
              {saving && (
                <Spinner className="size-4 motion-reduce:animate-none" />
              )}
              {t('device.save-recording')}
            </Button>
          </DialogFooter>
        </form>
      </DialogContent>
    </Dialog>
  );
};
