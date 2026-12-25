import { useRequest } from 'ahooks';
import { getSpyRoom } from '@/apis';

export const hasClient = (room: I.SpyRoom) =>
  room.connections.some((c) => c.userId === 'Client');

/** Connected devices, refreshed every 10 s while the page is visible. */
export const useRooms = (ready: boolean) =>
  useRequest(async () => (await getSpyRoom('')).data || [], {
    ready,
    pollingInterval: 10000,
    pollingWhenHidden: false,
    cacheKey: 'panel-rooms',
  });
