import { useCallback, useMemo, useState } from 'react';
import { create } from 'zustand';

export type WorkspaceTabKind = 'route' | 'network' | 'error';

export interface WorkspaceTab {
  id: string;
  kind: WorkspaceTabKind;
  refId: string;
  title: string;
  subtitle?: string;
  status?: 'ok' | 'warn' | 'error';
  subTab?: 'console' | 'network';
  /** Fallback page key when a ring-buffer step rotates out. */
  nodeKey?: string;
}

export interface OpenWorkspaceTabInput {
  kind: WorkspaceTabKind;
  refId: string;
  title: string;
  subtitle?: string;
  status?: 'ok' | 'warn' | 'error';
  subTab?: 'console' | 'network';
  nodeKey?: string;
}

export interface RevealRequest {
  nodeId: string;
  nonce: number;
}

export interface WorkspaceTabsController {
  tabs: WorkspaceTab[];
  activeTabId: string | null;
  openTab: (input: OpenWorkspaceTabInput) => void;
  focusTab: (id: string | null) => void;
  closeTab: (id: string) => void;
  closeOtherTabs: (id: string) => void;
  closeAllTabs: () => void;
  setTabSubTab: (id: string, subTab: 'console' | 'network') => void;
}

const MAX_TABS = 12;

const tabIdOf = (input: Pick<OpenWorkspaceTabInput, 'kind' | 'refId'>) =>
  `${input.kind}:${input.refId}`;

const addOrFocusTab = (
  tabs: WorkspaceTab[],
  activeTabId: string | null,
  input: OpenWorkspaceTabInput,
): { tabs: WorkspaceTab[]; activeTabId: string } => {
  const id = tabIdOf(input);
  const existing = tabs.find((tab) => tab.id === id);
  if (existing) {
    const nextTabs = input.subTab
      ? tabs.map((tab) =>
          tab.id === id ? { ...tab, subTab: input.subTab } : tab,
        )
      : tabs;
    return { tabs: nextTabs, activeTabId: id };
  }
  const nextTab: WorkspaceTab = {
    id,
    kind: input.kind,
    refId: input.refId,
    title: input.title,
    subtitle: input.subtitle,
    status: input.status,
    subTab: input.subTab ?? 'console',
    nodeKey: input.nodeKey,
  };
  let nextTabs = [...tabs, nextTab];
  if (nextTabs.length > MAX_TABS) {
    const dropIndex = nextTabs.findIndex((tab) => tab.id !== activeTabId);
    nextTabs = nextTabs.filter(
      (_, index) => index !== (dropIndex >= 0 ? dropIndex : 0),
    );
  }
  return { tabs: nextTabs, activeTabId: id };
};

const removeTab = (
  tabs: WorkspaceTab[],
  activeTabId: string | null,
  id: string,
): { tabs: WorkspaceTab[]; activeTabId: string | null } => {
  const index = tabs.findIndex((tab) => tab.id === id);
  if (index < 0) return { tabs, activeTabId };
  const nextTabs = tabs.filter((tab) => tab.id !== id);
  if (activeTabId !== id) return { tabs: nextTabs, activeTabId };
  const fallback = nextTabs[index] ?? nextTabs[index - 1] ?? null;
  return { tabs: nextTabs, activeTabId: fallback?.id ?? null };
};

interface DevtoolsTabsState extends WorkspaceTabsController {
  revealRequest: RevealRequest | null;
  requestReveal: (nodeId: string) => void;
  clearReveal: () => void;
  reset: () => void;
}

export const useDevtoolsTabsStore = create<DevtoolsTabsState>((set) => ({
  tabs: [],
  activeTabId: null,
  revealRequest: null,
  openTab: (input) =>
    set((state) => addOrFocusTab(state.tabs, state.activeTabId, input)),
  focusTab: (id) => set({ activeTabId: id }),
  closeTab: (id) =>
    set((state) => removeTab(state.tabs, state.activeTabId, id)),
  closeOtherTabs: (id) =>
    set((state) => ({
      tabs: state.tabs.filter((tab) => tab.id === id),
      activeTabId: state.tabs.some((tab) => tab.id === id) ? id : null,
    })),
  closeAllTabs: () => set({ tabs: [], activeTabId: null }),
  setTabSubTab: (id, subTab) =>
    set((state) => ({
      tabs: state.tabs.map((tab) =>
        tab.id === id ? { ...tab, subTab } : tab,
      ),
    })),
  requestReveal: (nodeId) =>
    set({ revealRequest: { nodeId, nonce: Date.now() } }),
  clearReveal: () => set({ revealRequest: null }),
  reset: () => set({ tabs: [], activeTabId: null, revealRequest: null }),
}));

/** Standalone React-state tab controller (used by Recordings Viewer & embeds). */
export const useLocalWorkspaceTabs = (): WorkspaceTabsController & {
  revealRequest: RevealRequest | null;
  requestReveal: (nodeId: string) => void;
  clearReveal: () => void;
} => {
  const [state, setState] = useState<{
    tabs: WorkspaceTab[];
    activeTabId: string | null;
  }>({ tabs: [], activeTabId: null });
  const [revealRequest, setRevealRequest] = useState<RevealRequest | null>(
    null,
  );

  const openTab = useCallback((input: OpenWorkspaceTabInput) => {
    setState((prev) => addOrFocusTab(prev.tabs, prev.activeTabId, input));
  }, []);

  const focusTab = useCallback((id: string | null) => {
    setState((prev) => ({ ...prev, activeTabId: id }));
  }, []);

  const closeTab = useCallback((id: string) => {
    setState((prev) => removeTab(prev.tabs, prev.activeTabId, id));
  }, []);

  const closeOtherTabs = useCallback((id: string) => {
    setState((prev) => ({
      tabs: prev.tabs.filter((tab) => tab.id === id),
      activeTabId: prev.tabs.some((tab) => tab.id === id) ? id : null,
    }));
  }, []);

  const closeAllTabs = useCallback(() => {
    setState({ tabs: [], activeTabId: null });
  }, []);

  const setTabSubTab = useCallback(
    (id: string, subTab: 'console' | 'network') => {
      setState((prev) => ({
        ...prev,
        tabs: prev.tabs.map((tab) =>
          tab.id === id ? { ...tab, subTab } : tab,
        ),
      }));
    },
    [],
  );

  const requestReveal = useCallback((nodeId: string) => {
    setRevealRequest({ nodeId, nonce: Date.now() });
  }, []);

  const clearReveal = useCallback(() => setRevealRequest(null), []);

  return useMemo(
    () => ({
      tabs: state.tabs,
      activeTabId: state.activeTabId,
      openTab,
      focusTab,
      closeTab,
      closeOtherTabs,
      closeAllTabs,
      setTabSubTab,
      revealRequest,
      requestReveal,
      clearReveal,
    }),
    [
      state.tabs,
      state.activeTabId,
      openTab,
      focusTab,
      closeTab,
      closeOtherTabs,
      closeAllTabs,
      setTabSubTab,
      revealRequest,
      requestReveal,
      clearReveal,
    ],
  );
};
