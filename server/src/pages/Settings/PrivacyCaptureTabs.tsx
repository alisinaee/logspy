import { useTranslation } from 'react-i18next';
import { Badge } from '@/components/ui/badge';
import { Switch } from '@/components/ui/switch';
import { SettingGroup, SettingRow } from './SettingRow';
import {
  BodyLimitEditor,
  NameListEditor,
  TriStateToggle,
  UrlLimitsEditor,
  UrlListEditor,
} from './ListEditors';
import { DEFAULT_PATTERNS, OPTIONAL_PATTERNS } from './settings-model';

const PATTERN_LABELS: Record<string, { name: string; example: string }> = {
  jwt: { name: 'Login tokens (JWT)', example: 'eyJhbGciOi...' },
  auth_scheme: {
    name: 'Bearer & Basic auth values',
    example: 'Bearer tok_...',
  },
  named_value: {
    name: 'Secrets written as name=value',
    example: 'password=...',
  },
  url_userinfo: {
    name: 'Passwords inside URLs',
    example: 'https://user:pass@...',
  },
  card: { name: 'Card numbers (Luhn check)', example: '4532 0151 ...' },
  phone: { name: 'Phone numbers', example: '+98 912 ..., 0912...' },
  iran_national_id: {
    name: 'Iranian national ID (mod-11)',
    example: '0084575948',
  },
};

interface TabProps {
  settings: I.RemoteSettingsData;
  disabled: boolean;
  errors: Record<string, string>;
  errorPrefix: string;
  onPatch: (next: I.RemoteSettingsData) => void;
}

const getErr = (errors: Record<string, string>, prefix: string, key: string) =>
  errors[`${prefix}${key}`];

export const PrivacyTab = ({
  settings,
  disabled,
  errors,
  errorPrefix,
  onPatch,
}: TabProps) => {
  const { t } = useTranslation();
  const { privacy } = settings;

  const updatePrivacy = (change: Partial<I.RemoteSettingsData['privacy']>) =>
    onPatch({ ...settings, privacy: { ...privacy, ...change } });

  const togglePattern = (id: string, on: boolean) => {
    const next = on
      ? Array.from(new Set([...privacy.patterns, id]))
      : privacy.patterns.filter((item) => item !== id);
    updatePrivacy({ patterns: next });
  };

  const renderPatternRows = (ids: string[], alwaysOn: boolean) =>
    ids.map((id) => {
      const meta = PATTERN_LABELS[id] || { name: id, example: '' };
      const checked = privacy.patterns.includes(id);
      return (
        <label
          key={id}
          className="flex min-h-11 cursor-pointer items-center justify-between gap-3 rounded-lg px-1 text-sm"
        >
          <span className="flex min-w-0 flex-wrap items-center gap-2">
            <span>{meta.name}</span>
            {alwaysOn && (
              <Badge variant="secondary" className="gap-1.5 font-normal">
                <span
                  aria-hidden="true"
                  className="size-1.5 shrink-0 rounded-full bg-success"
                />
                On by default
              </Badge>
            )}
            {meta.example && (
              <code className="font-mono text-[11px] text-muted-foreground">
                {meta.example}
              </code>
            )}
          </span>
          <span className="flex shrink-0 items-center gap-2">
            {alwaysOn && (
              <span className="text-xs text-muted-foreground">
                {checked ? 'Enforced' : 'Enforce'}
              </span>
            )}
            <Switch
              checked={checked}
              disabled={disabled}
              aria-label={
                alwaysOn ? `Enforce ${meta.name} on all devices` : meta.name
              }
              onCheckedChange={(on) => togglePattern(id, on)}
            />
          </span>
        </label>
      );
    });

  return (
    <>
      <SettingGroup
        title={t('settings.group.secrets', { defaultValue: 'Hidden secrets' })}
        keys={['privacy.headers', 'privacy.keys', 'privacy.patterns']}
      >
        <NameListEditor
          settingKey="privacy.headers"
          names={privacy.headers}
          placeholder="x-internal-token"
          disabled={disabled}
          error={getErr(errors, errorPrefix, 'privacy.headers')}
          onChange={(headers) => updatePrivacy({ headers })}
        />
        <NameListEditor
          settingKey="privacy.keys"
          names={privacy.keys}
          placeholder="iban"
          disabled={disabled}
          error={getErr(errors, errorPrefix, 'privacy.keys')}
          onChange={(keys) => updatePrivacy({ keys })}
        />
        <SettingRow
          settingKey="privacy.patterns"
          error={getErr(errors, errorPrefix, 'privacy.patterns')}
        >
          <div className="flex flex-col gap-1">
            <h4 className="m-0 text-xs font-semibold">
              Enforce on all devices
            </h4>
            <p className="m-0 text-xs text-muted-foreground">
              Active by default on devices. Switch on to prevent apps from
              opting out.
            </p>
            {renderPatternRows(DEFAULT_PATTERNS, true)}
          </div>
          <div className="flex flex-col gap-1">
            <h4 className="m-0 text-xs font-semibold">Optional patterns</h4>
            <p className="m-0 text-xs text-muted-foreground">
              Off unless switched on here or enabled by the app.
            </p>
            {renderPatternRows(OPTIONAL_PATTERNS, false)}
          </div>
        </SettingRow>
      </SettingGroup>

      <SettingGroup
        title={t('settings.group.bodies', { defaultValue: 'Body size' })}
        keys={[
          'privacy.maxBodyBytes',
          'privacy.bodyPreviewBytes',
          'privacy.urlLimits',
        ]}
      >
        <BodyLimitEditor
          settingKey="privacy.maxBodyBytes"
          valueBytes={privacy.maxBodyBytes}
          disabled={disabled}
          error={getErr(errors, errorPrefix, 'privacy.maxBodyBytes')}
          onChange={(maxBodyBytes) => updatePrivacy({ maxBodyBytes })}
        />
        <BodyLimitEditor
          settingKey="privacy.bodyPreviewBytes"
          valueBytes={privacy.bodyPreviewBytes}
          disabled={disabled}
          error={getErr(errors, errorPrefix, 'privacy.bodyPreviewBytes')}
          onChange={(bodyPreviewBytes) => updatePrivacy({ bodyPreviewBytes })}
        />
        <UrlLimitsEditor
          settingKey="privacy.urlLimits"
          limits={privacy.urlLimits}
          disabled={disabled}
          error={getErr(errors, errorPrefix, 'privacy.urlLimits')}
          onChange={(urlLimits) => updatePrivacy({ urlLimits })}
        />
      </SettingGroup>
    </>
  );
};

const CAPTURE_FIELDS: Array<
  keyof Omit<I.RemoteSettingsData['capture'], 'ignoreUrls'>
> = [
  'print',
  'debugPrint',
  'errors',
  'network',
  'ioHttpClient',
  'routes',
  'storage',
];

export const CaptureTab = ({
  settings,
  disabled,
  errors,
  errorPrefix,
  onPatch,
}: TabProps) => {
  const { t } = useTranslation();
  const { capture } = settings;

  const updateCapture = (change: Partial<I.RemoteSettingsData['capture']>) =>
    onPatch({ ...settings, capture: { ...capture, ...change } });

  return (
    <>
      <SettingGroup
        title={t('settings.group.sends', { defaultValue: 'What devices send' })}
        keys={CAPTURE_FIELDS.map((field) => `capture.${field}`)}
      >
        {CAPTURE_FIELDS.map((field) => (
          <TriStateToggle
            key={field}
            settingKey={`capture.${field}`}
            value={capture[field]}
            disabled={disabled}
            error={getErr(errors, errorPrefix, `capture.${field}`)}
            onChange={(val) => updateCapture({ [field]: val })}
          />
        ))}
      </SettingGroup>

      <SettingGroup
        title={t('settings.group.skipped', {
          defaultValue: 'Skipped requests',
        })}
        keys={['capture.ignoreUrls']}
      >
        <UrlListEditor
          settingKey="capture.ignoreUrls"
          items={capture.ignoreUrls}
          placeholder="/health"
          disabled={disabled}
          error={getErr(errors, errorPrefix, 'capture.ignoreUrls')}
          onChange={(ignoreUrls) => updateCapture({ ignoreUrls })}
        />
      </SettingGroup>
    </>
  );
};
