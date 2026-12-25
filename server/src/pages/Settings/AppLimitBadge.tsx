import { useId, useState } from 'react';
import { useTranslation } from 'react-i18next';
import { Badge } from '@/components/ui/badge';
import { Button } from '@/components/ui/button';

/** A short badge that opens its explanation, on a phone too. */
export const AppLimitBadge = ({ note }: { note: string }) => {
  const { t } = useTranslation();
  const [open, setOpen] = useState(false);
  const id = useId();
  return (
    <>
      <Button
        type="button"
        variant="ghost"
        size="touch"
        className="px-1"
        aria-expanded={open}
        aria-controls={id}
        aria-describedby={id}
        onClick={() => setOpen((v) => !v)}
      >
        <Badge variant="outline">{t('settings.limit.badge')}</Badge>
      </Button>
      <p id={id} className={open ? 'm-0 w-full text-xs' : 'sr-only'}>
        {t('settings.limit.explain', { note })}
      </p>
    </>
  );
};
