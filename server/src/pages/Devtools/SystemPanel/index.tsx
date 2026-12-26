import { memo } from 'react';
import { Activity, Cpu, RefreshCw } from 'lucide-react';
import { Button } from '@/components/ui/button';
import { PanelEmpty } from '@/components/panel';
import { useSocketMessageStore } from '@/store/socket-message';
import { useTranslation } from 'react-i18next';
import { useShallow } from 'zustand/react/shallow';
import { useDevice } from '../device-context';
import { SystemView } from './SystemView';

const SystemPanel = memo(() => {
  const [systemMsg, refresh] = useSocketMessageStore(
    useShallow((state) => [state.systemMsg, state.refresh]),
  );
  const device = useDevice();
  const { t } = useTranslation();

  return (
    <SystemView
      data={systemMsg}
      actions={
        <div className="flex items-center gap-1">
          {device && (
            <Button
              variant="ghost"
              size="icon-touch"
              aria-label="Check performance"
              title="Run /perf"
              className="md:size-8 md:min-h-0 md:min-w-0"
              onClick={() => void device.control.runAction('/perf')}
            >
              <Activity />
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
