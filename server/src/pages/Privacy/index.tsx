import { useCallback, useEffect, useState } from 'react';
import { useTranslation } from 'react-i18next';
import { CircleAlert, FlaskConical } from 'lucide-react';
import { getPrivacyPolicy, savePrivacyPolicy } from '@/apis';
import { RequestFailed } from '@/apis/RequestFailed';
import { Alert, AlertDescription, AlertTitle } from '@/components/ui/alert';
import { Badge } from '@/components/ui/badge';
import { Button } from '@/components/ui/button';
import { Card } from '@/components/ui/card';
import {
  Empty,
  EmptyContent,
  EmptyDescription,
  EmptyHeader,
  EmptyMedia,
  EmptyTitle,
} from '@/components/ui/empty';
import { Input } from '@/components/ui/input';
import { RadioGroup, RadioGroupItem } from '@/components/ui/radio-group';
import { Skeleton } from '@/components/ui/skeleton';
import { Spinner } from '@/components/ui/spinner';
import { Switch } from '@/components/ui/switch';
import { isDemo } from '@/utils/constants';
import { DeviceStatus } from './DeviceStatus';
import { NameList } from './NameList';
import {
  DEFAULT_PATTERNS,
  OPTIONAL_PATTERNS,
  bodyBytes,
  isChanged,
  nameProblem,
  readPolicy,
  toDraft,
} from './policy';

type Draft = ReturnType<typeof toDraft>;
type ListId = 'headers' | 'keys';

const NO_INPUT = { headers: '', keys: '' };
const NO_PROBLEM: Record<ListId, string | null> = {
  headers: null,
  keys: null,
};

const Shell = ({ children }: { children: React.ReactNode }) => {
  const { t } = useTranslation('translation', { keyPrefix: 'privacy' });
  return (
    <div className="mx-auto flex w-full max-w-2xl flex-col gap-3 p-3">
      <div>
        <h1 className="m-0 text-lg font-semibold">{t('title')}</h1>
        <p className="m-0 text-sm text-muted-foreground">{t('intro')}</p>
      </div>
      {children}
    </div>
  );
};

interface PatternsCardProps {
  patterns: string[];
  disabled: boolean;
  onToggle: (id: string, on: boolean) => void;
}

const PatternsCard = ({ patterns, disabled, onToggle }: PatternsCardProps) => {
  const { t } = useTranslation('translation', { keyPrefix: 'privacy' });
  const renderRows = (ids: string[], alwaysOn: boolean) =>
    ids.map((id) => {
      const name = t(`pattern-${id}`);
      const checked = patterns.includes(id);
      return (
        <label
          key={id}
          className="flex min-h-11 cursor-pointer items-center justify-between gap-3 text-sm"
        >
          <span className="flex min-w-0 flex-wrap items-center gap-2">
            <span>{name}</span>
            {alwaysOn && (
              <Badge variant="secondary" className="gap-1.5 font-normal">
                <span
                  aria-hidden="true"
                  className="size-1.5 shrink-0 rounded-full bg-success"
                />
                {t('pattern-default-badge')}
              </Badge>
            )}
          </span>
          <span className="flex shrink-0 items-center gap-2">
            {alwaysOn && (
              <span
                aria-hidden="true"
                className="text-xs text-muted-foreground"
              >
                {checked ? t('pattern-enforced') : t('pattern-enforce')}
              </span>
            )}
            <Switch
              checked={checked}
              disabled={disabled}
              aria-label={
                alwaysOn ? t('pattern-enforce-aria', { name })! : undefined
              }
              onCheckedChange={(on) => onToggle(id, on)}
            />
          </span>
        </label>
      );
    });

  return (
    <Card className="gap-3 p-4">
      <h2 className="m-0 text-base font-semibold">{t('patterns')}</h2>
      <div className="flex flex-col gap-1">
        <h3 className="m-0 text-sm font-medium">
          {t('patterns-default-title')}
        </h3>
        <p className="m-0 mb-1 text-sm text-muted-foreground">
          {t('patterns-default')}
        </p>
        {renderRows(DEFAULT_PATTERNS, true)}
      </div>
      <div className="flex flex-col gap-1 border-t border-border pt-3">
        <h3 className="m-0 text-sm font-medium">
          {t('patterns-optional-title')}
        </h3>
        <p className="m-0 mb-1 text-sm text-muted-foreground">
          {t('patterns-optional')}
        </p>
        {renderRows(OPTIONAL_PATTERNS, false)}
      </div>
    </Card>
  );
};

const Privacy = () => {
  const { t } = useTranslation('translation', { keyPrefix: 'privacy' });
  const { t: common } = useTranslation();

  const [policy, setPolicy] = useState<I.PrivacyPolicy | null>(null);
  const [draft, setDraft] = useState<Draft | null>(null);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [inputs, setInputs] = useState(NO_INPUT);
  const [problems, setProblems] = useState(NO_PROBLEM);
  const [saving, setSaving] = useState(false);
  const [saved, setSaved] = useState(false);
  const [conflict, setConflict] = useState(false);
  const [saveError, setSaveError] = useState<string | null>(null);

  const show = (next: I.PrivacyPolicy) => {
    setPolicy(next);
    setDraft(toDraft(next));
    setInputs(NO_INPUT);
    setProblems(NO_PROBLEM);
  };

  const load = useCallback(async () => {
    setPolicy(null);
    setDraft(null);
    setLoadError(null);
    setSaved(false);
    setConflict(false);
    setSaveError(null);
    try {
      show(readPolicy(await getPrivacyPolicy()));
    } catch (error: any) {
      setLoadError(error?.message || '');
    }
  }, []);

  useEffect(() => {
    if (!isDemo) load();
  }, [load]);

  const dirty =
    !!policy &&
    !!draft &&
    (isChanged(draft, policy) || !!inputs.headers || !!inputs.keys);

  useEffect(() => {
    if (!dirty) return;
    const warn = (event: BeforeUnloadEvent) => event.preventDefault();
    window.addEventListener('beforeunload', warn);
    return () => window.removeEventListener('beforeunload', warn);
  }, [dirty]);

  if (isDemo) {
    return (
      <div className="min-h-0 flex-1 overflow-y-auto">
        <Shell>
          <Empty>
            <EmptyHeader>
              <EmptyMedia variant="icon">
                <FlaskConical />
              </EmptyMedia>
              <EmptyDescription>{t('demo')}</EmptyDescription>
            </EmptyHeader>
          </Empty>
        </Shell>
      </div>
    );
  }

  if (!policy || !draft) {
    return (
      <div className="min-h-0 flex-1 overflow-y-auto">
        <Shell>
          {loadError === null ? (
            <div aria-busy="true" className="flex flex-col gap-3">
              <span className="sr-only" role="status">
                {t('loading')}
              </span>
              {[0, 1, 2].map((key) => (
                <Skeleton key={key} className="h-32 w-full" />
              ))}
            </div>
          ) : (
            <Empty role="alert">
              <EmptyHeader>
                <EmptyMedia variant="icon">
                  <CircleAlert className="text-destructive" />
                </EmptyMedia>
                <EmptyTitle>{t('load-failed')}</EmptyTitle>
                <EmptyDescription>{loadError}</EmptyDescription>
              </EmptyHeader>
              <EmptyContent>
                <Button variant="outline" size="touch" onClick={load}>
                  {common('common.retry', { defaultValue: 'Retry' })}
                </Button>
              </EmptyContent>
            </Empty>
          )}
        </Shell>
      </div>
    );
  }

  const readOnly = !policy.editable;
  const disabled = readOnly || saving;

  const edit = (change: Partial<Draft>) => {
    setDraft((current) => current && { ...current, ...change });
    setSaved(false);
    setSaveError(null);
  };

  const type = (id: ListId, value: string) => {
    setInputs((current) => ({ ...current, [id]: value }));
    setProblems((current) => ({ ...current, [id]: null }));
    setSaved(false);
  };

  /** The list with the typed name, or null when that name is not accepted. */
  const add = (id: ListId) => {
    const name = inputs[id].trim();
    const problem = nameProblem(name, draft[id]);
    setProblems((current) => ({ ...current, [id]: problem }));
    if (problem) return null;
    const list = [...draft[id], name];
    edit({ [id]: list });
    setInputs((current) => ({ ...current, [id]: '' }));
    return list;
  };

  const bytes = bodyBytes(draft);

  const save = async () => {
    // A name that was typed but not added is part of what the user means.
    const headers = inputs.headers.trim() ? add('headers') : draft.headers;
    const keys = inputs.keys.trim() ? add('keys') : draft.keys;
    if (!headers || !keys || bytes === undefined) return;
    setSaving(true);
    setSaveError(null);
    try {
      const res = await savePrivacyPolicy({
        version: policy.version,
        headers,
        keys,
        patterns: draft.patterns,
        maxBodyBytes: bytes,
      });
      show(readPolicy(res));
      setSaved(true);
    } catch (error: any) {
      if (error instanceof RequestFailed && error.statusCode === 409) {
        setConflict(true);
      } else {
        setSaveError(error?.message || '');
      }
    } finally {
      setSaving(false);
    }
  };

  const togglePattern = (id: string, on: boolean) =>
    edit({
      patterns: on
        ? [...draft.patterns, id]
        : draft.patterns.filter((item) => item !== id),
    });

  return (
    <div className="flex min-h-0 flex-1 flex-col">
      <div className="min-h-0 flex-1 overflow-y-auto">
        <Shell>
          {readOnly && (
            <Alert>
              <AlertTitle>{t('read-only')}</AlertTitle>
              <AlertDescription>{t('read-only-hint')}</AlertDescription>
            </Alert>
          )}
          {(['headers', 'keys'] as const).map((id) => (
            <NameList
              key={id}
              id={id}
              names={draft[id]}
              value={inputs[id]}
              problem={problems[id]}
              disabled={disabled}
              onChange={(value) => type(id, value)}
              onAdd={() => add(id)}
              onRemove={(name) =>
                edit({ [id]: draft[id].filter((item) => item !== name) })
              }
            />
          ))}
          <PatternsCard
            patterns={draft.patterns}
            disabled={disabled}
            onToggle={togglePattern}
          />
          <Card className="gap-3 p-4">
            <h2 id="body-title" className="m-0 text-base font-semibold">
              {t('body')}
            </h2>
            <RadioGroup
              aria-labelledby="body-title"
              value={draft.limitBody ? 'limit' : 'app'}
              disabled={disabled}
              onValueChange={(value) => edit({ limitBody: value === 'limit' })}
              className="gap-0"
            >
              {['app', 'limit'].map((value) => (
                <label
                  key={value}
                  className="flex min-h-11 cursor-pointer items-center gap-3 text-sm"
                >
                  <RadioGroupItem value={value} />
                  {t(`body-${value}`)}
                </label>
              ))}
            </RadioGroup>
            {draft.limitBody && (
              <div className="flex flex-col gap-1">
                <label htmlFor="body-size" className="text-sm font-medium">
                  {t('body-size')}
                </label>
                <Input
                  id="body-size"
                  inputMode="decimal"
                  disabled={disabled}
                  value={draft.bodyKb}
                  aria-invalid={bytes === undefined}
                  aria-describedby="body-size-hint"
                  onChange={(event) => edit({ bodyKb: event.target.value })}
                  className="h-11 max-w-40 md:text-base"
                />
                <p
                  id="body-size-hint"
                  role={bytes === undefined ? 'alert' : undefined}
                  className={`m-0 text-sm ${
                    bytes === undefined
                      ? 'text-destructive'
                      : 'text-muted-foreground'
                  }`}
                >
                  {t(bytes === undefined ? 'body-invalid' : 'body-hint')}
                </p>
              </div>
            )}
          </Card>
          <DeviceStatus version={policy.version} />
        </Shell>
      </div>

      {!readOnly && (dirty || saved || conflict || saveError !== null) && (
        <div className="shrink-0 border-t border-border bg-card pb-[env(safe-area-inset-bottom)]">
          <div className="mx-auto flex w-full max-w-2xl flex-col gap-2 p-3">
            {conflict ? (
              <>
                <div role="alert">
                  <p className="m-0 text-sm font-medium text-warning">
                    {t('conflict')}
                  </p>
                  <p className="m-0 text-sm text-muted-foreground">
                    {t('conflict-hint')}
                  </p>
                </div>
                <Button size="touch" onClick={load}>
                  {t('load-latest')}
                </Button>
              </>
            ) : (
              <>
                {saveError !== null && (
                  <p role="alert" className="m-0 text-sm text-destructive">
                    {t('save-failed')}: {saveError}
                  </p>
                )}
                <div className="flex items-center gap-2">
                  <p
                    role="status"
                    className="m-0 min-w-0 flex-1 text-sm text-muted-foreground"
                  >
                    {dirty ? t('unsaved') : saved ? t('saved') : ''}
                  </p>
                  {dirty && (
                    <>
                      <Button
                        variant="outline"
                        size="touch"
                        disabled={saving}
                        onClick={() => {
                          show(policy);
                          setSaveError(null);
                        }}
                      >
                        {t('discard')}
                      </Button>
                      <Button
                        size="touch"
                        disabled={saving || bytes === undefined}
                        onClick={save}
                      >
                        {saving && <Spinner className="size-4" />}
                        {t('save')}
                      </Button>
                    </>
                  )}
                </div>
              </>
            )}
          </div>
        </div>
      )}
    </div>
  );
};

export default Privacy;
