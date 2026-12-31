import { createContext, ReactNode, useContext, useId, useState } from 'react';
import { useTranslation } from 'react-i18next';
import copy from 'copy-to-clipboard';
import { Copy, ExternalLink, RotateCcw } from 'lucide-react';
import { Button } from '@/components/ui/button';
import { Switch } from '@/components/ui/switch';
import { message } from '@/utils/message';
import { appLimitNote } from './app-limit';
import { getFieldDocUrl, SCHEMA_MAP } from './FieldDocLink';
import { scopeRule, splitDescription } from './search-model';

/** The quiet surface every group of settings sits on. */
export const SURFACE = 'rounded-xl border border-border/40 bg-card';

export interface RowState {
  /** Keys that differ from the default in the shown scope. */
  changed: Set<string>;
  /** Keys that differ from what is published. */
  unsaved: Set<string>;
  /** Keys the search found, `null` without a search. */
  visible: Set<string> | null;
  disabled: boolean;
  onReset: (key: string) => void;
}

const NO_KEYS = new Set<string>();

export const RowContext = createContext<RowState>({
  changed: NO_KEYS,
  unsaved: NO_KEYS,
  visible: null,
  disabled: false,
  onReset: () => undefined,
});

/** Defaults the schema leaves as `null` although the app does not decide. */
const PANEL_DEFAULTS: Record<string, string> = {
  'reports.errors': 'off',
  'reports.requests': 'off',
  'reports.autoScreenshot': 'off',
  'reports.breadcrumbs': '20',
};

const SCOPE_RULES = {
  joined: 'Global and project values are joined; the stricter one wins.',
  stricter: 'Off in Global or in the project wins.',
  replaces: 'A project value replaces the Global one.',
};

const defaultText = (key: string, value: unknown) => {
  if (PANEL_DEFAULTS[key]) return PANEL_DEFAULTS[key];
  if (value === null) return 'not set, the app decides';
  if (Array.isArray(value))
    return value.length ? value.join(', ') : 'none added';
  if (typeof value === 'object') return 'none';
  return String(value);
};

const Details = ({ id, settingKey }: { id: string; settingKey: string }) => {
  const { t } = useTranslation();
  const field = SCHEMA_MAP.get(settingKey);
  if (!field) return null;
  const { rest, inCode } = splitDescription(field.description);
  const note = appLimitNote(field);
  const rule = scopeRule(field.key);
  const facts: Array<[string, ReactNode]> = [
    [
      t('settings.row.default', { defaultValue: 'Default' }),
      defaultText(field.key, field.default),
    ],
    [
      t('settings.row.key', { defaultValue: 'Key' }),
      <span key="key" className="flex flex-wrap items-center gap-1">
        <code className="break-all font-mono">{field.key}</code>
        <Button
          type="button"
          variant="ghost"
          size="icon-touch"
          aria-label={String(
            t('settings.row.copy', {
              key: field.key,
              defaultValue: 'Copy key {{key}}',
            }),
          )}
          onClick={() => {
            copy(field.key);
            message.success(
              t('settings.row.copied', { defaultValue: 'Key copied' }),
            );
          }}
        >
          <Copy />
        </Button>
      </span>,
    ],
    ...(inCode
      ? ([
          [
            t('settings.row.code', { defaultValue: 'In code' }),
            <code key="code" className="break-words font-mono">
              {inCode}
            </code>,
          ],
        ] as Array<[string, ReactNode]>)
      : []),
    [
      t('settings.row.applies', { defaultValue: 'Applies' }),
      field.applies === 'live' ? 'Without a restart' : 'At the next start',
    ],
    [
      t('settings.row.wins', { defaultValue: 'Who wins' }),
      `${note ? t('settings.limit.explain', { note }) : 'The panel decides.'} ${
        SCOPE_RULES[rule]
      }`,
    ],
  ];
  return (
    <div id={id} className="flex flex-col gap-2 text-xs text-muted-foreground">
      {rest && <p className="m-0">{rest}</p>}
      <dl className="m-0 grid grid-cols-1 gap-x-4 gap-y-1 sm:grid-cols-[6rem_minmax(0,1fr)]">
        {facts.map(([term, value]) => (
          <div key={term} className="contents">
            <dt className="font-medium text-foreground">{term}</dt>
            <dd className="m-0 min-w-0">{value}</dd>
          </div>
        ))}
      </dl>
      <a
        href={getFieldDocUrl(field)}
        target="_blank"
        rel="noreferrer"
        aria-label={`Docs for ${field.label}`}
        className="inline-flex min-h-11 items-center gap-1 self-start text-primary-text hover:underline"
      >
        {t('settings.row.docs', { defaultValue: 'Docs' })}
        <ExternalLink className="size-3" />
      </a>
    </div>
  );
};

interface SettingRowProps {
  settingKey: string;
  /** Makes the label a `<label>` of this control. */
  htmlFor?: string;
  error?: string;
  /** Switch, select or number, at the right. */
  control?: ReactNode;
  /** Keeps a small control beside the label on a phone too. */
  inline?: boolean;
  /** A wide editor, below. */
  children?: ReactNode;
}

export const SettingRow = ({
  settingKey,
  htmlFor,
  error,
  control,
  inline = false,
  children,
}: SettingRowProps) => {
  const { t } = useTranslation();
  const { changed, unsaved, visible, disabled, onReset } =
    useContext(RowContext);
  const [open, setOpen] = useState(false);
  const detailsId = useId();
  const field = SCHEMA_MAP.get(settingKey);
  if (!field || (visible && !visible.has(settingKey))) return null;

  const isChanged = changed.has(settingKey);
  const Label = htmlFor ? 'label' : 'h3';

  return (
    <div data-setting={settingKey} className="flex flex-col gap-2 px-4 py-2.5">
      <div
        className={`flex min-h-11 justify-between gap-2 sm:flex-row sm:items-center sm:gap-6 ${
          inline ? 'flex-row items-center' : 'flex-col'
        }`}
      >
        <div className="flex min-w-0 flex-1 flex-col">
          <div className="flex flex-wrap items-center gap-x-2">
            <Label
              htmlFor={htmlFor}
              className="m-0 text-sm font-medium text-foreground"
            >
              {field.label}
            </Label>
            {(isChanged || unsaved.has(settingKey)) && (
              <span className="inline-flex items-center gap-1 text-xs text-primary-text">
                <span
                  aria-hidden="true"
                  className="size-1.5 rounded-full bg-current"
                />
                {unsaved.has(settingKey)
                  ? t('settings.row.unsaved', {
                      defaultValue: 'Not published',
                    })
                  : t('settings.row.changed', { defaultValue: 'Changed' })}
              </span>
            )}
            <button
              type="button"
              aria-expanded={open}
              aria-controls={open ? detailsId : undefined}
              aria-label={String(
                t('settings.row.details-of', {
                  label: field.label,
                  defaultValue: 'Details of {{label}}',
                }),
              )}
              onClick={() => setOpen((value) => !value)}
              className="-my-3 inline-flex min-h-11 min-w-11 cursor-pointer items-center justify-center rounded-md border-0 bg-transparent px-1 text-xs text-muted-foreground outline-none hover:text-foreground hover:underline focus-visible:ring-3 focus-visible:ring-ring/50 aria-expanded:text-foreground"
            >
              {t('settings.row.details', { defaultValue: 'Details' })}
            </button>
          </div>
          <p className="m-0 text-xs text-muted-foreground">
            {splitDescription(field.description).summary}
          </p>
        </div>
        {(control || isChanged) && (
          <div
            className={`flex flex-wrap items-center gap-2 sm:w-auto sm:max-w-[60%] sm:justify-end ${
              inline ? 'shrink-0' : 'w-full'
            }`}
          >
            {isChanged && (
              <Button
                type="button"
                variant="ghost"
                size="touch"
                className="px-2 text-xs"
                disabled={disabled}
                aria-label={String(
                  t('settings.row.reset-of', {
                    label: field.label,
                    defaultValue: 'Reset {{label}}',
                  }),
                )}
                onClick={() => onReset(settingKey)}
              >
                <RotateCcw />
                {t('settings.row.reset', { defaultValue: 'Reset' })}
              </Button>
            )}
            {control}
          </div>
        )}
      </div>
      {error && (
        <p role="alert" className="m-0 text-xs text-destructive">
          {error}
        </p>
      )}
      {children}
      {open && <Details id={detailsId} settingKey={settingKey} />}
    </div>
  );
};

export const SettingGroup = ({
  title,
  keys,
  children,
}: {
  title: string;
  keys: string[];
  children: ReactNode;
}) => {
  const { visible } = useContext(RowContext);
  if (visible && !keys.some((key) => visible.has(key))) return null;
  return (
    <section className="flex min-w-0 flex-col gap-2">
      <h2 className="m-0 text-sm font-semibold">{title}</h2>
      <div className={`${SURFACE} divide-y divide-border/40`}>{children}</div>
    </section>
  );
};

export const Rows = ({
  state,
  children,
}: {
  state: RowState;
  children: ReactNode;
}) => <RowContext.Provider value={state}>{children}</RowContext.Provider>;

/** A switch with a 44px target around it. */
export const RowSwitch = (props: React.ComponentProps<typeof Switch>) => (
  <label className="flex min-h-11 min-w-11 cursor-pointer items-center justify-end">
    <Switch {...props} />
  </label>
);
