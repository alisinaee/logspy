import { useEffect, useRef, useState } from 'react';
import { useRequest } from 'ahooks';
import { useTranslation } from 'react-i18next';
import { Link } from 'react-router-dom';
import { getSpyRoom } from '@/apis';
import { Alert, AlertDescription, AlertTitle } from '@/components/ui/alert';
import { Button } from '@/components/ui/button';
import { Card } from '@/components/ui/card';
import { Input } from '@/components/ui/input';
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from '@/components/ui/select';
import { Spinner } from '@/components/ui/spinner';
import { DeviceCommandError, sendDeviceCommand } from '@/utils/device-command';
import { deviceLabel, tryBlocker } from '../Settings/devices-model';
import { tryCommand } from './try-command';

interface Reply {
  text: string;
  failed: boolean;
}

/** Sends the draft to one device with `/settings try`, or ends the trial. */
export const TryOnDevice = ({ draft }: { draft: I.RemoteSettingsData }) => {
  const { t } = useTranslation();
  const [address, setAddress] = useState('');
  const [secret, setSecret] = useState('');
  const [sending, setSending] = useState(false);
  const [reply, setReply] = useState<Reply | null>(null);

  const { data, error } = useRequest(
    async () => {
      const res = await getSpyRoom();
      if (!res?.success) throw new Error(res?.message);
      return (res.data || []).filter((room) =>
        room.connections.some(({ userId }) => userId === 'Client'),
      );
    },
    { pollingInterval: 5000, pollingWhenHidden: false },
  );

  const replyRef = useRef<HTMLDivElement | null>(null);
  // The answer must be seen without scrolling.
  useEffect(() => {
    if (reply) replyRef.current?.scrollIntoView({ block: 'nearest' });
  }, [reply]);

  const rooms = data ?? [];
  const room = rooms.find((r) => r.address === address);
  const blocker = room ? tryBlocker(room) : '';
  const blocked = sending || Boolean(room?.useSecret && !secret);

  const send = async (stop: boolean) => {
    if (!room) return;
    setSending(true);
    setReply(null);
    try {
      const answer = await sendDeviceCommand(
        room.address,
        tryCommand(stop ? null : draft),
        secret,
      );
      setReply({ text: answer.text, failed: answer.level === 'error' });
    } catch (e) {
      const code = e instanceof DeviceCommandError ? e.code : 'failed';
      setReply({
        text:
          e instanceof DeviceCommandError
            ? String(t(`lab.try.${code}`))
            : String((e as Error).message),
        failed: true,
      });
    } finally {
      setSending(false);
    }
  };

  const query = new URLSearchParams({ address });
  if (room?.useSecret && secret) query.set('secret', secret);

  return (
    <Card className="gap-3 p-4 border border-border/40 ring-0">
      <div>
        <h2 className="m-0 text-sm font-semibold">{t('lab.try.title')}</h2>
        <p className="m-0 text-xs text-muted-foreground">
          {t('lab.try.intro')}
        </p>
      </div>

      {error && !data ? (
        <Alert variant="destructive">
          <AlertDescription>{t('lab.try.load-failed')}</AlertDescription>
        </Alert>
      ) : rooms.length === 0 ? (
        <p className="m-0 text-sm text-muted-foreground">{t('lab.try.none')}</p>
      ) : (
        <Select
          value={room ? address : ''}
          onValueChange={(value) => {
            setAddress(value || '');
            setSecret('');
            setReply(null);
          }}
        >
          <SelectTrigger
            className="h-11 w-full"
            aria-label={String(t('lab.try.device'))}
          >
            <SelectValue placeholder={String(t('lab.try.choose'))}>
              {room ? deviceLabel(room) : t('lab.try.choose')}
            </SelectValue>
          </SelectTrigger>
          <SelectContent>
            {rooms.map((r) => (
              <SelectItem key={r.address} value={r.address}>
                {deviceLabel(r)}
              </SelectItem>
            ))}
          </SelectContent>
        </Select>
      )}

      {room?.useSecret && !blocker && (
        <Input
          type="password"
          autoComplete="off"
          className="h-11"
          aria-label={String(t('lab.try.secret'))}
          placeholder={String(t('lab.try.secret'))}
          value={secret}
          onChange={(e) => setSecret(e.target.value)}
        />
      )}

      {blocker && (
        <p className="m-0 text-sm text-warning">{t(`lab.try.${blocker}`)}</p>
      )}

      {room && (
        <div className="flex flex-wrap items-center gap-2">
          {!blocker && (
            <>
              <Button
                type="button"
                size="touch"
                disabled={blocked}
                onClick={() => send(false)}
              >
                {sending && <Spinner className="size-4" />}
                {t('lab.try.send')}
              </Button>
              <Button
                type="button"
                size="touch"
                variant="outline"
                disabled={blocked}
                onClick={() => send(true)}
              >
                {t('lab.try.stop')}
              </Button>
            </>
          )}
          <Button
            variant="ghost"
            size="touch"
            nativeButton={false}
            render={<Link to={`/devtools?${query}`} />}
          >
            {t('lab.try.open-device')}
          </Button>
        </div>
      )}

      <div ref={replyRef} role="status" className="empty:hidden">
        {reply && (
          <div
            className={`break-words rounded-lg border p-3 text-sm ${
              reply.failed
                ? 'border-destructive/50 text-destructive'
                : 'border-border'
            }`}
          >
            <p className="m-0 font-medium">{t('lab.try.reply')}</p>
            <p className="m-0">{reply.text}</p>
          </div>
        )}
      </div>
    </Card>
  );
};
