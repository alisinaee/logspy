import { useState } from 'react';
import { useTranslation } from 'react-i18next';
import { ChevronDown, ChevronUp } from 'lucide-react';
import { Button } from '@/components/ui/button';
import { Card } from '@/components/ui/card';
import { Input } from '@/components/ui/input';
import { Switch } from '@/components/ui/switch';
import { Textarea } from '@/components/ui/textarea';
import { SCHEMA_MAP } from '../Settings/FieldDocLink';
import { APP_SWITCHES, badNames, engineApp } from './app-limits-model';
import { toListItem } from './tweaks-model';

export interface AppLimitValues {
  off: string[];
  maxKB: string;
  keys: string;
  headers: string;
}

interface AppLimitsProps {
  limits: AppLimitValues;
  onChange: (next: AppLimitValues) => void;
}

export const AppLimits = ({ limits, onChange }: AppLimitsProps) => {
  const { t } = useTranslation();
  const [open, setOpen] = useState(false);
  const set = Boolean(engineApp(limits) || limits.keys || limits.headers);

  const names = (list: 'keys' | 'headers') => {
    const bad = badNames(limits[list]) as string[];
    return (
      <label className="flex flex-col gap-1 text-sm">
        {t(`lab.app.${list}`)}
        <Textarea
          rows={2}
          value={limits[list]}
          onChange={(e) => onChange({ ...limits, [list]: e.target.value })}
          className="font-mono text-xs"
        />
        {bad.length > 0 && (
          <span className="text-xs text-destructive">
            {t('lab.app.bad-names', { names: bad.join(', ') })}
          </span>
        )}
      </label>
    );
  };

  return (
    <Card className="gap-3 p-4 border border-border/40 ring-0">
      <h2 className="m-0 text-sm font-semibold">
        <Button
          type="button"
          variant="ghost"
          size="touch"
          className="h-auto! w-full justify-between whitespace-normal px-0 text-left text-sm"
          aria-expanded={open}
          onClick={() => setOpen((v) => !v)}
        >
          <span>
            {t('lab.app.title')}
            {set && (
              <span className="block text-xs font-normal text-muted-foreground">
                {t('lab.app.set')}
              </span>
            )}
          </span>
          {open ? <ChevronUp /> : <ChevronDown />}
        </Button>
      </h2>
      {open && (
        <div className="flex flex-col gap-3 border-t border-border pt-3">
          <p className="m-0 text-xs text-muted-foreground">
            {t('lab.app.intro')}
          </p>
          <fieldset className="m-0 grid grid-cols-1 gap-x-4 border-0 p-0 sm:grid-cols-2">
            <legend className="p-0 text-sm font-medium">
              {t('lab.app.off')}
            </legend>
            {APP_SWITCHES.map((name) => (
              <label
                key={name}
                className="flex min-h-11 items-center justify-between gap-2 text-sm"
              >
                <span>{SCHEMA_MAP.get(`capture.${name}`)?.label ?? name}</span>
                <Switch
                  checked={limits.off.includes(name)}
                  onCheckedChange={(on) =>
                    onChange({
                      ...limits,
                      off: toListItem(limits.off, name, on),
                    })
                  }
                />
              </label>
            ))}
          </fieldset>
          <label className="flex flex-col gap-1 text-sm">
            {t('lab.app.max')}
            <Input
              type="number"
              min={0}
              placeholder={String(t('lab.app.not-set'))}
              value={limits.maxKB}
              onChange={(e) => onChange({ ...limits, maxKB: e.target.value })}
              className="h-11 font-mono"
            />
          </label>
          {names('keys')}
          {names('headers')}
        </div>
      )}
    </Card>
  );
};
