import { HeaderActions } from './components/HeaderActions';
import { MainContent } from './components/MainContent';
import { FooterInput } from './components/FooterInput';
import { useSocketMessageStore } from '@/store/socket-message';
import { ErrorDetailDrawer } from '@/components/ErrorDetailDrawer';
import { useDevice } from '../device-context';

const ConsolePanel = () => {
  const isLogspy = useSocketMessageStore((state) => {
    const info = state.clientInfo;
    return !!info && (info.sdk === 'logspy' || info.browser.type === 'logspy');
  });
  // A LOGSPY device cannot run code, but from 1.1.0 it takes `/` commands.
  const device = useDevice();
  return (
    <div className="console-panel flex h-full min-h-0 flex-col">
      <HeaderActions />
      <div className="flex min-h-0 flex-1">
        <MainContent />
        <ErrorDetailDrawer />
      </div>
      {device ? (
        <FooterInput key="commands" actions={device.tags.actions} />
      ) : (
        !isLogspy && <FooterInput />
      )}
    </div>
  );
};

export default ConsolePanel;
