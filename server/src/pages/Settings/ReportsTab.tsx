import { useTranslation } from 'react-i18next';
import { ChoiceSelect, NumberInput } from './RowControls';
import { RowSwitch, SettingGroup, SettingRow } from './SettingRow';
import { MAX_BREADCRUMBS } from './settings-model';

export interface ReportsSettings {
  errors: boolean | null;
  requests: boolean | null;
  autoScreenshot: boolean | null;
  breadcrumbs: number | null;
}

const SWITCHES = ['errors', 'requests', 'autoScreenshot'] as const;

export const ReportsTab = ({
  reports,
  project,
  disabled,
  errors,
  errorPrefix,
  onChange,
}: {
  reports: ReportsSettings;
  /** A project can inherit, so it needs three choices, not a switch. */
  project: boolean;
  disabled: boolean;
  errors: Record<string, string>;
  errorPrefix: string;
  onChange: (next: ReportsSettings) => void;
}) => {
  const { t } = useTranslation();
  const err = (key: string) => errors[`${errorPrefix}reports.${key}`];
  const labels = {
    errors: String(
      t('settings.reports.errors', { defaultValue: 'Store errors' }),
    ),
    requests: String(
      t('settings.reports.requests', {
        defaultValue: 'Store failed requests',
      }),
    ),
    autoScreenshot: String(
      t('settings.reports.autoScreenshot', {
        defaultValue: 'Auto-screenshot on issue',
      }),
    ),
  };

  return (
    <SettingGroup
      title={t('settings.reports.title', {
        defaultValue: 'What devices report',
      })}
      keys={[
        'reports.errors',
        'reports.requests',
        'reports.autoScreenshot',
        'reports.breadcrumbs',
      ]}
    >
      {SWITCHES.map((key) => (
        <SettingRow
          key={key}
          settingKey={`reports.${key}`}
          error={err(key)}
          inline={!project}
          control={
            project ? (
              <ChoiceSelect
                label={labels[key]}
                unset={String(
                  t('settings.reports.inherit', {
                    defaultValue: 'Same as Global',
                  }),
                )}
                value={reports[key] === null ? null : String(reports[key])}
                options={[
                  { value: 'true', label: 'On' },
                  { value: 'false', label: 'Off' },
                ]}
                disabled={disabled}
                onChange={(next) =>
                  onChange({
                    ...reports,
                    [key]: next === null ? null : next === 'true',
                  })
                }
              />
            ) : (
              <RowSwitch
                aria-label={labels[key]}
                checked={reports[key] === true}
                disabled={disabled}
                onCheckedChange={(on) =>
                  onChange({ ...reports, [key]: on ? true : null })
                }
              />
            )
          }
        />
      ))}
      <SettingRow
        settingKey="reports.breadcrumbs"
        htmlFor="reports-breadcrumbs"
        error={err('breadcrumbs')}
        control={
          <NumberInput
            id="reports-breadcrumbs"
            min={0}
            max={MAX_BREADCRUMBS}
            placeholder="20"
            disabled={disabled}
            value={reports.breadcrumbs}
            onChange={(breadcrumbs) => onChange({ ...reports, breadcrumbs })}
          />
        }
      />
    </SettingGroup>
  );
};
