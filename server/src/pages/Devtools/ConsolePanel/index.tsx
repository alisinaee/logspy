import { HeaderActions } from './components/HeaderActions';
import { MainContent } from './components/MainContent';
import { FooterInput } from './components/FooterInput';
import { useSocketMessageStore } from '@/store/socket-message';
import { ErrorDetailDrawer } from '@/components/ErrorDetailDrawer';

const ConsolePanel = () => {
  // A LOGSPY device cannot run code sent from the panel.
  const canExecute = useSocketMessageStore((state) => {
    const info = state.clientInfo;
    return !(info && (info.sdk === 'logspy' || info.browser.type === 'logspy'));
  });
  return (
    <div className="console-panel flex h-full min-h-0 flex-col">
      <HeaderActions />
      <div className="flex min-h-0 flex-1">
        <MainContent />
        <ErrorDetailDrawer />
      </div>
      {canExecute && <FooterInput />}
    </div>
  );
};

export default ConsolePanel;
