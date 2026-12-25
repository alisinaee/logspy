import { memo } from 'react';
import { Button } from '@/components/ui/button';
import { PanelEmpty } from '@/components/panel';
import { useSocketMessageStore } from '@/store/socket-message';
import { Cpu, RefreshCw } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { useShallow } from 'zustand/react/shallow';
import { SystemView } from './SystemView';

const SystemPanel = memo(() => {
  const [systemMsg, refresh] = useSocketMessageStore(
    useShallow((state) => [state.systemMsg, state.refresh]),
  );
  const { t } = useTranslation();

  return (
    <SystemView
      data={systemMsg}
      actions={
        <Button
          variant="ghost"
          size="icon-touch"
          aria-label={t('common.refresh')!}
          className="md:size-8 md:min-h-0 md:min-w-0"
          onClick={() => refresh('system')}
        >
          <RefreshCw />
        </Button>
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
