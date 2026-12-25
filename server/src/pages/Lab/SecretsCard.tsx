import { useState } from 'react';
import { useTranslation } from 'react-i18next';
import { ShieldAlert, ShieldCheck } from 'lucide-react';
import { Button } from '@/components/ui/button';
import { Card } from '@/components/ui/card';
import { Spinner } from '@/components/ui/spinner';
import { Rule, Runs, useRules } from './useRules';
import {
  addRules,
  collectVisible,
  findRule,
  removeRules,
} from './secrets-model';
import type { CustomSample, SimResult } from './types';

interface Secret {
  scenario: string;
  title: string;
  id: string;
  label: string;
}

interface SecretsCardProps {
  results: SimResult[];
  /** The result of the user's own data, when it was run. */
  own: SimResult | null;
  custom: CustomSample;
  /** The engine under the app's limits. */
  runs: Runs;
  /** The merged draft, what a device would follow. */
  effective: I.RemoteSettingsData;
  /** The settings a fix is written to, and the name of that scope. */
  scope: I.RemoteSettingsData;
  scopeName: string;
  /** Off while the published settings are shown. */
  canHide: boolean;
  onChange: (next: I.RemoteSettingsData) => void;
}

const FIRST = 5;

export const SecretsCard = ({
  results,
  own,
  custom,
  runs,
  effective,
  scope,
  scopeName,
  canHide,
  onChange,
}: SecretsCardProps) => {
  const { t } = useTranslation();
  const [note, setNote] = useState('');
  const [showAll, setShowAll] = useState(false);
  const [added, setAdded] = useState<Array<{ scope: string; rules: Rule[] }>>(
    [],
  );
  const visible = collectVisible(own ? [...results, own] : results) as Secret[];
  const last = added[added.length - 1];
  const summary = visible.length
    ? t('lab.secrets.visible', { count: visible.length })
    : t('lab.secrets.none');
  const ownCount = own ? collectVisible([own]).length : null;

  const describe = (rules: Rule[]) =>
    rules.map((r) => t(`lab.secrets.${r.list}`, { name: r.name })).join(', ');

  const found = useRules(canHide ? visible : [], effective, custom, runs);

  const hide = (rules: Rule[]) => {
    setAdded((list) => [...list, { scope: scopeName, rules }]);
    setNote(String(t('lab.secrets.hidden-by', { rule: describe(rules) })));
    onChange(addRules(scope, rules) as I.RemoteSettingsData);
  };

  const undo = () => {
    setAdded((list) => list.slice(0, -1));
    setNote('');
    onChange(removeRules(scope, last.rules) as I.RemoteSettingsData);
  };

  const Icon = visible.length ? ShieldAlert : ShieldCheck;

  return (
    <Card
      className={`gap-2 border p-4 ring-0 ${
        visible.length ? 'border-destructive/60' : 'border-success/60'
      }`}
    >
      <h2
        className={`m-0 flex items-center gap-2 text-sm font-semibold ${
          visible.length ? 'text-destructive' : 'text-success'
        }`}
      >
        <Icon aria-hidden="true" className="size-5 shrink-0" />
        {summary}
      </h2>
      <p role="status" className="sr-only">
        {summary}.{' '}
        {ownCount === null ? '' : t('lab.secrets.own', { count: ownCount })}{' '}
        {note}
      </p>

      {visible.length === 0 && (
        <p className="m-0 text-sm text-muted-foreground">
          {t('lab.secrets.none-hint')}
        </p>
      )}

      {visible.length > 0 && (
        <ul className="m-0 list-none divide-y divide-border/40 p-0">
          {(showAll ? visible : visible.slice(0, FIRST)).map((secret) => {
            const id = `${secret.scenario}/${secret.id}`;
            const rules = found[id];
            return (
              <li key={id} className="flex items-center gap-2 py-1">
                <span className="min-w-0 flex-1 break-words text-sm">
                  {secret.label}
                  <span className="block text-xs text-muted-foreground">
                    {t('lab.secrets.in', { scenario: secret.title })}
                  </span>
                  {canHide && rules === null && (
                    <span className="block text-xs">
                      {t('lab.secrets.no-rule', { secret: secret.label })}
                    </span>
                  )}
                </span>
                {canHide && rules !== null && (
                  <Button
                    type="button"
                    variant="outline"
                    size="touch"
                    disabled={!rules}
                    aria-label={String(
                      t('lab.secrets.hide-label', {
                        secret: secret.label,
                        scenario: secret.title,
                      }),
                    )}
                    onClick={() => rules && hide(rules)}
                  >
                    {!rules && <Spinner className="size-4" />}
                    {t('lab.secrets.hide')}
                  </Button>
                )}
              </li>
            );
          })}
        </ul>
      )}
      {visible.length > FIRST && (
        <Button
          type="button"
          variant="ghost"
          size="touch"
          className="self-start"
          aria-expanded={showAll}
          onClick={() => setShowAll((value) => !value)}
        >
          {showAll
            ? t('lab.secrets.fewer', { defaultValue: 'Show fewer' })
            : t('lab.secrets.all', {
                total: visible.length,
                defaultValue: 'Show all {{total}}',
              })}
        </Button>
      )}

      {note && <p className="m-0 text-sm">{note}</p>}
      {canHide && last && last.scope === scopeName && (
        <Button
          type="button"
          variant="ghost"
          size="touch"
          className="self-start"
          onClick={undo}
        >
          {t('lab.secrets.undo')}: {describe(last.rules)}
        </Button>
      )}
    </Card>
  );
};
