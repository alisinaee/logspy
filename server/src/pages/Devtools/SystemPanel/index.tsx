import { memo, useState } from 'react';
import { Activity, Cpu, RefreshCw } from 'lucide-react';
import { Button } from '@/components/ui/button';
import { PanelEmpty } from '@/components/panel';
import { useSocketMessageStore } from '@/store/socket-message';
import { message } from '@/utils/message';
import { useTranslation } from 'react-i18next';
import { useShallow } from 'zustand/react/shallow';
import { useDevice } from '../device-context';
import { SystemView } from './SystemView';

const SystemPanel = memo(() => {
  const [systemMsg, refresh] = useSocketMessageStore(
    useShallow((state) => [state.systemMsg, state.refresh]),
  );
  const device = useDevice();
  const [perfSummary, setPerfSummary] = useState<string | null>(null);
  const { t } = useTranslation();

  const checkPerf = async () => {
    if (!device) return;
    const text = await device.control.sendSlash('/perf');
    if (text) {
      setPerfSummary(text);
      message.success('Updated performance snapshot');
    }
  };

  const perfCard = perfSummary ? (
    <section className="m-3 rounded-lg border border-border bg-card p-3">
      <div className="mb-1.5 flex items-center gap-1.5 text-xs font-semibold">
        <Activity className="size-3.5 text-primary" />
        <span>Live Performance</span>
      </div>
      <pre className="m-0 font-mono text-xs whitespace-pre-wrap text-foreground">
        {perfSummary}
      </pre>
    </section>
  ) : null;

  return (
    <SystemView
      data={systemMsg}
      header={perfCard}
      actions={
        <div className="flex items-center gap-1">
          {device && (
            <Button
              variant="outline"
              size="sm"
              className="h-8 gap-1.5 text-xs"
              aria-label="Check performance"
              title="Run /perf"
              disabled={!!device.control.busy}
              onClick={() => void checkPerf()}
            >
              <Activity className="size-3.5" />
              Perf
            </Button>
          )}
          <Button
            variant="ghost"
            size="icon-touch"
            aria-label={t('common.refresh')!}
            className="md:size-8 md:min-h-0 md:min-w-0"
            onClick={() => refresh('system')}
          >
            <RefreshCw />
          </Button>
        </div>
      }
      empty={
        <PanelEmpty
          icon={<Cpu />}
          title={t('system.empty', { defaultValue: 'No system data' })}
        />
      }
    />
  );
});

export default SystemPanel;
