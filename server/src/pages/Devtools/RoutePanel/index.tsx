import { useMemo } from 'react';
import { useShallow } from 'zustand/react/shallow';
import { Route } from 'lucide-react';
import { useSocketMessageStore } from '@/store/socket-message';
import { PanelEmpty } from '@/components/panel';
import useSearch from '@/utils/useSearch';
import { routesFromConsole } from '@/utils/device-session';
import { useTrackingOffEmpty } from '../device-context';
import { RouteNode, RouteView } from './RouteView';

const RoutePanel = () => {
  const [consoleMsg, networkMsg] = useSocketMessageStore(
    useShallow((state) => [state.consoleMsg, state.networkMsg]),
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
