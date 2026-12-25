import { useRequest } from 'ahooks';
import { useState } from 'react';
import { Link } from 'react-router-dom';
import { useTranslation } from 'react-i18next';
import { Button } from '@/components/ui/button';
import { getRemoteSettings, saveRemoteSettings } from '@/apis';
import { message } from '@/utils/message';

/** Reads the settings again just before writing, so nothing else changes. */
const turnOnReports = async () => {
  const { data } = await getRemoteSettings();
  const { settings } = data;
  await saveRemoteSettings({
    version: data.version,
    settings: {
      ...settings,
      reports: { ...settings.reports, errors: true, requests: true },
    },
    projects: data.projects,
    note: 'Reports turned on',
  });
};

export const ReportsOff = ({
  project,
  onDone,
}: {
  project: string;
  onDone: () => Promise<unknown>;
}) => {
  const { t } = useTranslation();
  const { data } = useRequest(async () => (await getRemoteSettings()).data);
  const [saving, setSaving] = useState(false);
  const [saved, setSaved] = useState(false);

  const turnOn = async () => {
    setSaving(true);
    try {
      await turnOnReports();
      setSaved(true);
      message.success(String(t('reports.off.done', 'Reports are on')));
      await onDone();
    } catch (e: any) {
      message.error(
        e?.message ||
          String(t('reports.off.failed', 'Could not turn reports on')),
      );
    } finally {
      setSaving(false);
    }
  };

  return (
    <section className="rounded-lg border border-border/40 bg-card p-4">
      <h2 className="text-sm font-semibold">
        {t('reports.off.title', 'Reports are off')}
      </h2>
      <p className="mt-1 max-w-prose text-sm text-muted-foreground">
        {t(
          'reports.off.stored',
          'With reports on, apps send errors and failed requests to this server: the message, stack, screen, app version, device name, user id if the app sets one, and the last steps before the error. Request and response bodies, headers and stored values are never sent. Reports are off by default.',
        )}
      </p>
      {data && !data.editable ? (
        <p className="mt-3 max-w-prose text-sm">
          {t(
            'reports.off.no-password',
            'This server has no panel password, so settings cannot be changed here. Start the server with AUTH_PASSWORD set, then sign in.',
          )}
        </p>
      ) : (
        <Button
          size="touch"
          className="mt-3 md:h-9 md:text-sm"
          disabled={!data || saving}
          onClick={turnOn}
        >
          {t('reports.off.turn-on', 'Turn on reports')}
        </Button>
      )}
      {saved && project && (
        <p role="status" className="mt-3 text-sm">
          {t(
            'reports.off.project-off',
            'Saved. If this stays here, the settings of this project switch reports off.',
          )}{' '}
          <Link to="/settings" className="text-primary-text underline">
            {t('nav.settings', 'Settings')}
          </Link>
        </p>
      )}
    </section>
  );
};
