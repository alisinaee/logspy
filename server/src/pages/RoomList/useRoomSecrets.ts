import { useCallback, useRef } from 'react';
import { usePopupRef } from '@/utils/withPopup';
import type { IArgs } from './DebugButton/SecretModal';

/** Asks once per room and remembers the secret in memory for this visit. */
export const useRoomSecrets = () => {
  const modalRef = usePopupRef<IArgs, string>();
  const secrets = useRef(new Map<string, string>());
  // There is one modal, so requests take turns.
  const queue = useRef<Promise<unknown>>(Promise.resolve());

  const getSecret = useCallback(
    ({ address, useSecret }: I.SpyRoom): Promise<string> => {
      if (!useSecret) return Promise.resolve('');
      const ask = async () => {
        const known = secrets.current.get(address);
        if (known !== undefined) return known;
        const secret = await modalRef.current!.popup({ address });
        secrets.current.set(address, secret);
        return secret;
      };
      const next = queue.current.then(ask, ask);
      queue.current = next;
      return next;
    },
    [modalRef],
  );
  const forgetSecret = useCallback((address: string) => {
    secrets.current.delete(address);
  }, []);

  return { modalRef, getSecret, forgetSecret };
};
