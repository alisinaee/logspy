import copy from 'copy-to-clipboard';
import { Copy } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { Button } from '@/components/ui/button';
import { message } from '@/utils/message';
import { ChoiceSelect, NumberInput } from './RowControls';
import { RowSwitch, SettingGroup, SettingRow, SURFACE } from './SettingRow';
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

  const dsnHost =
    typeof window !== 'undefined' ? window.location.host : 'localhost:6752';
  const dsnProto =
    typeof window !== 'undefined'
      ? window.location.protocol.replace(':', '')
      : 'http';
  const dsn = `${dsnProto}://logspy@${dsnHost}/default`;

  return (
    <div className="flex flex-col gap-4">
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

      <section className={`${SURFACE} flex flex-col gap-3 p-4`}>
        <div className="flex flex-wrap items-start justify-between gap-2">
          <div>
            <h2 className="m-0 text-sm font-semibold">
              Sentry SDK drop-in DSN
            </h2>
            <p className="m-0 mt-0.5 text-xs text-muted-foreground">
              Any app using an official Sentry SDK can send errors directly to
              LOGSPY via <code>/api/:project/envelope/</code> or{' '}
              <code>/api/:project/store/</code>. Replace <code>default</code>{' '}
              with your project name and <code>logspy</code> with{' '}
              <code>LOGSPY_INGEST_KEY</code> if enabled.
            </p>
          </div>
          <Button
            type="button"
            variant="outline"
            size="sm"
            onClick={() => {
              if (copy(dsn)) message.success('DSN copied');
            }}
          >
            <Copy />
            Copy DSN
          </Button>
        </div>
        <pre className="m-0 overflow-x-auto rounded-lg border border-border/60 bg-background/70 p-3 font-mono text-xs">
          {dsn}
        </pre>
      </section>
    </div>
  );
};
