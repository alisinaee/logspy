import { ReactNode, useState } from 'react';
import { useTranslation } from 'react-i18next';
import { ChevronDown, ChevronUp, SlidersHorizontal } from 'lucide-react';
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
import { Switch } from '@/components/ui/switch';
import { ChoiceSelect } from '../Settings/RowControls';
import { effectiveAccent, toListItem, withAccent } from './tweaks-model';

interface QuickTweaksProps {
  /** The settings a change is written to. */
  scope: I.RemoteSettingsData;
  /** What counts: `scope` on top of Global. */
  effective: I.RemoteSettingsData;
  /** Global, when `scope` is a project. */
  global: I.RemoteSettingsData | null;
  onChange: (next: I.RemoteSettingsData) => void;
}

/** Every tweak is one cell: the label above, a 44px control below. */
const Cell = ({
  label,
  note,
  children,
}: {
  label: ReactNode;
  note?: ReactNode;
  children: ReactNode;
}) => (
  <div className="flex min-w-0 flex-col gap-1">
    <span className="text-xs text-muted-foreground">{label}</span>
    <div className="flex h-11 min-w-0 items-center gap-2 [&>button[role=combobox]]:w-full">
      {children}
    </div>
    {note && <span className="text-xs text-muted-foreground">{note}</span>}
  </div>
);

const SwitchRow = ({
  label,
  checked,
  locked,
  onChange,
}: {
  label: string;
  checked: boolean;
  locked?: boolean;
  onChange: (on: boolean) => void;
}) => {
  const { t } = useTranslation();
  return (
    <Cell label={label} note={locked && t('lab.tweaks.global')}>
      <label className="flex h-11 min-w-11 items-center">
        <Switch
          aria-label={label}
          checked={checked}
          disabled={locked}
          onCheckedChange={onChange}
        />
      </label>
    </Cell>
  );
};

const StorageRow = ({
  scope,
  effective,
  global,
  onChange,
}: QuickTweaksProps) => {
  const { t } = useTranslation();
  // Storage is joined with Global: once off there, a project cannot open it.
  const locked = global?.capture.storage === false;
  const value = effective.capture.storage;
  return (
    <Cell
      label={t('lab.tweaks.storage')}
      note={locked && t('lab.tweaks.global')}
    >
      <ChoiceSelect
        label={String(t('lab.tweaks.storage'))}
        unset={String(t('lab.tweaks.default'))}
        value={value === null ? null : value ? 'on' : 'off'}
        options={[
          { value: 'on', label: String(t('lab.tweaks.on')) },
          { value: 'off', label: String(t('lab.tweaks.off')) },
        ]}
        disabled={Boolean(locked)}
        onChange={(next) =>
          onChange({
            ...scope,
            capture: {
              ...scope.capture,
              storage: next === null ? null : next === 'on',
            },
          })
        }
      />
    </Cell>
  );
};

const LookRows = ({ scope, effective, global, onChange }: QuickTweaksProps) => {
  const setTheme = (change: Partial<I.RemoteSettingsData['theme']>) =>
    onChange({ ...scope, theme: { ...scope.theme, ...change } });
  const rtlGlobal = global?.strings.textDirection === 'rtl';
  const maxBytes = effective.privacy.maxBodyBytes;

  const field = (label: string, control: ReactNode) => (
    <Cell label={label}>{control}</Cell>
  );

  return (
    <>
      <SwitchRow
        label="RTL direction"
        checked={effective.strings.textDirection === 'rtl'}
        onChange={(on) =>
          onChange({
            ...scope,
            strings: {
              ...scope.strings,
              textDirection: on ? 'rtl' : rtlGlobal ? 'ltr' : null,
            },
          })
        }
      />
      {field(
        'Preset',
        <Select
          value={effective.theme.preset || 'dark'}
          onValueChange={(val) =>
            setTheme({
              preset:
                val === 'light' || val === 'app' || val === 'dark' ? val : null,
            })
          }
        >
          <SelectTrigger
            aria-label="Preset"
            className="w-full data-[size=default]:h-11"
          >
            <SelectValue />
          </SelectTrigger>
          <SelectContent>
            <SelectItem value="dark">Dark</SelectItem>
            <SelectItem value="light">Light</SelectItem>
            <SelectItem value="app">App</SelectItem>
          </SelectContent>
        </Select>,
      )}
      {field(
        'Max KB',
        <Input
          type="number"
          min={0}
          max={2048}
          aria-label="Max body size in KB"
          placeholder="App default"
          value={maxBytes === null ? '' : String(Math.round(maxBytes / 1024))}
          onChange={(e) => {
            const raw = e.target.value;
            onChange({
              ...scope,
              privacy: {
                ...scope.privacy,
                maxBodyBytes:
                  raw === ''
                    ? null
                    : Math.min(2048, Math.max(0, Number(raw))) * 1024,
              },
            });
          }}
          className="h-11 font-mono"
        />,
      )}
      {field(
        'Accent',
        <>
          <input
            type="color"
            aria-label="Accent colour"
            value={effectiveAccent(effective.theme).toLowerCase()}
            onChange={(e) =>
              onChange(
                withAccent(scope, effective, e.target.value.toUpperCase()),
              )
            }
            className="h-11 w-14 cursor-pointer rounded border border-input bg-transparent p-1"
          />
          <Button
            type="button"
            variant="ghost"
            size="touch"
            aria-label="Reset accent"
            onClick={() => onChange(withAccent(scope, effective, null))}
          >
            Reset
          </Button>
        </>,
      )}
    </>
  );
};

export const QuickTweaks = (props: QuickTweaksProps) => {
  const { scope, effective, global, onChange } = props;
  const [open, setOpen] = useState(true);

  const pattern = (id: string, label: string) => (
    <SwitchRow
      label={label}
      checked={effective.privacy.patterns.includes(id)}
      locked={global?.privacy.patterns.includes(id)}
      onChange={(on) =>
        onChange({
          ...scope,
          privacy: {
            ...scope.privacy,
            patterns: toListItem(scope.privacy.patterns, id, on),
          },
        })
      }
    />
  );

  return (
    <Card className="gap-3 p-4 border border-border/40 ring-0">
      <h2 className="m-0 text-sm font-semibold">
        <Button
          type="button"
          variant="ghost"
          size="touch"
          className="w-full justify-between px-0 text-sm"
          aria-expanded={open}
          onClick={() => setOpen((v) => !v)}
        >
          <span className="flex items-center gap-2">
            <SlidersHorizontal className="size-4 text-muted-foreground" />
            Quick tweaks
          </span>
          {open ? <ChevronUp /> : <ChevronDown />}
        </Button>
      </h2>
      {open && (
        <div className="grid grid-cols-1 gap-x-6 gap-y-3 border-t border-border/40 pt-3 sm:grid-cols-2 md:grid-cols-3">
          {pattern('phone', 'Phone pattern')}
          {pattern('iran_national_id', 'Iranian national ID')}
          <SwitchRow
            label="Ignore /health"
            checked={effective.capture.ignoreUrls.includes('/health')}
            locked={global?.capture.ignoreUrls.includes('/health')}
            onChange={(on) =>
              onChange({
                ...scope,
                capture: {
                  ...scope.capture,
                  ignoreUrls: toListItem(
                    scope.capture.ignoreUrls,
                    '/health',
                    on,
                  ),
                },
              })
            }
          />
          <StorageRow {...props} />
          <LookRows {...props} />
        </div>
      )}
    </Card>
  );
};
