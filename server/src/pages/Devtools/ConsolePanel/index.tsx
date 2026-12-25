import { HeaderActions } from './components/HeaderActions';
import { MainContent } from './components/MainContent';
import { FooterInput } from './components/FooterInput';
import { useSocketMessageStore } from '@/store/socket-message';
import { ErrorDetailDrawer } from '@/components/ErrorDetailDrawer';
import { useDevice } from '../device-context';
import { isLogspyNativeClient } from '@/utils/sdk-id';

const ConsolePanel = () => {
  const isNativeLogspy = useSocketMessageStore((state) => {
    const info = state.clientInfo;
    return (
      !!info &&
      (isLogspyNativeClient(info.sdk) ||
        isLogspyNativeClient(info.browser.type))
    );
  });
  // Native LOGSPY devices cannot run code, but from 1.1.0 they take `/` commands.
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
        !isNativeLogspy && <FooterInput />
      )}
    </div>
  );
};

export default ConsolePanel;
