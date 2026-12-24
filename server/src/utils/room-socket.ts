import { API_BASE_URL } from '@/apis/request';
import { resolveProtocol } from '@/utils';

/** The address a panel uses to join a room. */
export const roomSocketUrl = (address: string, secret = '') => {
  const [, protocol] = resolveProtocol();
  const params = new URLSearchParams({
    address,
    userId: 'Debugger',
    secret,
  });
  return `${protocol}${API_BASE_URL}/api/v1/ws/room/join?${params.toString()}`;
};
