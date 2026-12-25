import { usePopupRef } from '@/utils/withPopup';
import { useCallback } from 'react';
import { useTranslation } from 'react-i18next';
import { useHref, useNavigate } from 'react-router-dom';
import { IArgs, SecretModal } from './SecretModal';
import LockSvg from '@/assets/image/lock.svg?react';
import { Button } from '@/components/ui/button';
import {
  Tooltip,
  TooltipTrigger,
  TooltipContent,
} from '@/components/ui/tooltip';

interface Props {
  room: I.SpyRoom;
}

export const DebugButton = ({ room }: Props) => {
  const { t } = useTranslation();
  const { connections, address, useSecret } = room;
  const client = connections.find(({ userId }) => userId === 'Client');
  const modalRef = usePopupRef<IArgs, string>();
  const devtoolPath = useHref('/devtools');
  const navigate = useNavigate();

  const startDebug = useCallback(async () => {
    try {
      const params = new URLSearchParams({ address });
      if (useSecret) {
        const secret = await modalRef.current?.popup({
          address,
        });
        if (secret) params.set('secret', secret);
      }
      const query = `?${params.toString()}`;
      // Inside a frame (the demo, an embedded panel) a new tab loses the frame.
      if (window.self !== window.top) {
        navigate(`/devtools${query}`);
      } else {
        window.open(`${devtoolPath}${query}`, '_blank', 'noopener,noreferrer');
      }
    } catch (e) {}
  }, [address, devtoolPath, modalRef, navigate, useSecret]);

  const buttonElement = (
    <Button
      variant="default"
      size="touch"
      disabled={!client}
      className="w-full md:h-9 md:text-sm"
      onClick={startDebug}
    >
      {room.useSecret && <LockSvg className="size-4" />}
      <span>{t('common.debug')}</span>
    </Button>
  );

  return (
    <div>
      {!client ? (
        <Tooltip>
          <TooltipTrigger
            render={
              <span tabIndex={0} className="block w-full cursor-not-allowed" />
            }
          >
            {buttonElement}
          </TooltipTrigger>
          <TooltipContent>
            {t('socket.client-not-in-connection')}
          </TooltipContent>
        </Tooltip>
      ) : (
        buttonElement
      )}
      <SecretModal ref={modalRef} />
    </div>
  );
};
