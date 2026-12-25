import { create } from 'zustand';

/**
 * The "Failed" filter of the live Network tab. It combines with the filter by
 * type, and like that one it stays on while other tabs are open.
 */
export const useFailedFilter = create<{
  failedOnly: boolean;
  setFailedOnly: (failedOnly: boolean) => void;
}>((set) => ({
  failedOnly: false,
  setFailedOnly: (failedOnly) => set({ failedOnly }),
}));
