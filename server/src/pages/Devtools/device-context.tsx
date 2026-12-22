// The controls change with every render, so memoizing them would do nothing.
/* eslint-disable react/jsx-no-constructed-context-values */
/**
 * The open device's tags and controls. Null for devices without the `tracking`
 * tag, and outside Devtools (the recording viewer).
 */
import { createContext, ReactNode, useContext, useState } from 'react';
import { useRequest } from 'ahooks';
import { useTranslation } from 'react-i18next';
import { Pause, Play } from 'lucide-react';
import { getSpyRoom } from '@/apis';
import { SaveRecordingDialog } from '@/components/device/SaveRecordingDialog';
import {
  DeviceControl,
  useDeviceControl,
} from '@/components/device/useDeviceControl';
import { PanelEmpty } from '@/components/panel';
import { Button } from '@/components/ui/button';
import { Spinner } from '@/components/ui/spinner';
import { DeviceTags, parseDeviceTags } from '@/utils/device-tags';

interface DeviceValue {
  tags: DeviceTags;
  control: DeviceControl;
  openSave: () => void;
}

const DeviceContext = createContext<DeviceValue | null>(null);

export const useDevice = () => useContext(DeviceContext);

const NO_TAGS: DeviceTags = {
  tracking: false,
  recordingSince: null,
  userId: '',
  traits: {},
  actions: [],
};

export const DeviceProvider = ({
  address,
  secret,
  children,
}: {
  address: string;
  secret: string;
  children: ReactNode;
}) => {
  const [saveOpen, setSaveOpen] = useState(false);
  // The open device does not receive its tags, so read them from the list.
  const { data: tags, runAsync } = useRequest(
    async () => {
      const res = await getSpyRoom('');
      return parseDeviceTags(
        res.data?.find((room) => room.address === address)?.tags,
      );
    },
    {
      pollingInterval: 5000,
      pollingWhenHidden: false,
      refreshDeps: [address],
      onError: () => undefined,
    },
  );
  const control = useDeviceControl({
    address,
    tags: tags || NO_TAGS,
    getSecret: () => Promise.resolve(secret),
    refresh: () => runAsync().catch(() => undefined),
  });

  return (
    <DeviceContext.Provider
      value={tags ? { tags, control, openSave: () => setSaveOpen(true) } : null}
    >
      {children}
      <SaveRecordingDialog
        control={control}
        open={saveOpen}
        onOpenChange={setSaveOpen}
      />
    </DeviceContext.Provider>
  );
};

/** The panel's own empty state, or a way to start tracking when it is off. */
export const useTrackingOffEmpty = () => {
  const { t } = useTranslation();
  const device = useDevice();
  if (!device || device.control.tracking) return null;
  const { control } = device;
  return (
    <PanelEmpty
      icon={<Pause />}
      title={t('device.off-title')}
      description={t('device.off-description')!}
      action={
        <Button
          size="touch"
          className="md:h-9 md:text-sm"
          aria-busy={control.busy === 'tracking'}
          onClick={() => void control.setTracking(true)}
        >
          {control.busy === 'tracking' ? (
            <Spinner className="size-4 motion-reduce:animate-none" />
          ) : (
            <Play />
          )}
          {t('device.start-tracking')}
        </Button>
      }
    />
  );
};
