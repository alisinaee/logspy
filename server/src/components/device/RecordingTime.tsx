import { useEffect, useState } from 'react';
import { useTranslation } from 'react-i18next';
import { cn } from '@/lib/utils';

const format = (ms: number) => {
  const total = Math.max(0, Math.floor(ms / 1000));
  const h = Math.floor(total / 3600);
  const rest = [Math.floor(total / 60) % 60, total % 60]
    .map((n) => String(n).padStart(2, '0'))
    .join(':');
  return h ? `${h}:${rest}` : rest;
};

/** A dot, the word "Recording" and the running time. */
export const RecordingTime = ({
  since,
  className,
}: {
  since: number;
  className?: string;
}) => {
  const { t } = useTranslation();
  const [now, setNow] = useState(Date.now);
  useEffect(() => {
    const timer = window.setInterval(() => setNow(Date.now()), 1000);
    return () => window.clearInterval(timer);
  }, []);

  return (
    <span
      role="timer"
      className={cn(
        'inline-flex items-center gap-1.5 whitespace-nowrap font-medium text-destructive',
        className,
      )}
    >
      <span
        aria-hidden="true"
        className="size-2 rounded-full bg-current motion-safe:animate-pulse"
      />
      {t('device.recording')}
      <span className="tabular-nums">{format(now - since)}</span>
    </span>
  );
};
