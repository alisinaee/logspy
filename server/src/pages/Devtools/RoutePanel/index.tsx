import { useMemo } from 'react';
import { useShallow } from 'zustand/react/shallow';
import { Route } from 'lucide-react';
import { useSocketMessageStore } from '@/store/socket-message';
import { useDevtoolsTabsStore } from '@/store/devtools-tabs';
import { PanelEmpty } from '@/components/panel';
import useSearch from '@/utils/useSearch';
import { useThrottledValue } from '@/utils/useThrottledValue';
import { routesFromConsole } from '@/utils/device-session';
import { useTrackingOffEmpty } from '../device-context';
import { RouteNode, RouteView } from './RouteView';

const RoutePanel = () => {
  const [liveConsole, liveNetwork] = useSocketMessageStore(
    useShallow((state) => [state.consoleMsg, state.networkMsg]),
  );
  // The map is rebuilt from every console line. Under a log flood that is
  // many times a second, so follow the stream at a calmer pace.
  const consoleMsg = useThrottledValue(liveConsole, 750);
  const networkMsg = useThrottledValue(liveNetwork, 750);
  const tabsController = useDevtoolsTabsStore(
    useShallow((state) => ({
      tabs: state.tabs,
      activeTabId: state.activeTabId,
      openTab: state.openTab,
      focusTab: state.focusTab,
      closeTab: state.closeTab,
      closeOtherTabs: state.closeOtherTabs,
      closeAllTabs: state.closeAllTabs,
      setTabSubTab: state.setTabSubTab,
    })),
  );
  const [revealRequest, clearReveal] = useDevtoolsTabsStore(
    useShallow((state) => [state.revealRequest, state.clearReveal]),
  );
  const { address = '' } = useSearch();
  const trackingOff = useTrackingOffEmpty();
  const nodes = useMemo(
    () => routesFromConsole(consoleMsg) as RouteNode[],
    [consoleMsg],
  );

  return (
    <RouteView
      nodes={nodes}
      console={consoleMsg}
      network={networkMsg}
      deviceId={address}
      tabsController={tabsController}
      hideLocalTabBar
      revealRequest={revealRequest}
      onClearReveal={clearReveal}
      empty={
        trackingOff || (
          <PanelEmpty
            icon={<Route />}
            title="No routes yet"
            description="Open a page, dialog, or bottom sheet on the device. The map fills in from those navigation logs."
          />
        )
      }
    />
  );
};

export default RoutePanel;
