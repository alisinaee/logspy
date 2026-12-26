import { useCallback, useEffect, useMemo, useState } from 'react';
import type { SpyConsole } from '@huolala-tech/page-spy-types';
import {
  useLocalWorkspaceTabs,
  type RevealRequest,
  type WorkspaceTabsController,
} from '@/store/devtools-tabs';
import { ResolvedNetworkInfo } from '@/utils';
import { consoleLineText } from '@/utils/device-session';
import {
  buildFlowModel,
  sliceFlowAtStep,
  type FlowModel,
  type FlowNodeItem,
  type FlowPlaybackStep,
  type FlowRouteNode,
} from '@/utils/flow-map.js';
import { FlowCanvas } from './FlowCanvas';
import {
  FlowPlaybackBar,
  type ReplayController,
  type ReplaySpeed,
} from './FlowPlaybackBar';
import { OpenedTabView } from './OpenedTabView';
import { WorkspaceTabBar } from './WorkspaceTabBar';

export type RouteNode = FlowRouteNode;
export type { ReplayController, ReplaySpeed };
export { pageLogText, downloadPageLogs } from './OpenedTabView';

interface RouteViewProps {
  /** The steps of the console lines, worked out by the caller. */
  nodes: RouteNode[];
  console: SpyConsole.DataItem[];
  network: ResolvedNetworkInfo[];
  /** Names the downloaded file. */
  deviceId: string;
  /** Shown while there are no steps. */
  empty: JSX.Element;
  /** Optional precomputed flow model (avoids recomputing in Recordings Viewer). */
  model?: FlowModel;
  /** Optional external workspace tab controller (global Devtools or lifted Viewer). */
  tabsController?: WorkspaceTabsController;
  /** Optional external replay controller (synced with Recordings Timeline). */
  replay?: ReplayController;
  /** Hide the internal workspace tab bar when the host already renders one. */
  hideLocalTabBar?: boolean;
  /** External reveal-on-map request when host manages the tab bar. */
  revealRequest?: RevealRequest | null;
  onClearReveal?: () => void;
}

/** Interactive Flow Map, minimap, closable tabs, and step-by-step replay view. */
export const RouteView = ({
  nodes,
  console: consoleMsg,
  network: networkMsg,
  deviceId,
  empty,
  model: externalModel,
  tabsController: externalTabs,
  replay: externalReplay,
  hideLocalTabBar = false,
  revealRequest: externalReveal,
  onClearReveal: externalClearReveal,
}: RouteViewProps) => {
  const localTabs = useLocalWorkspaceTabs();
  const tabs = externalTabs ?? localTabs;
  const revealRequest = externalReveal ?? localTabs.revealRequest;
  const clearReveal = externalClearReveal ?? localTabs.clearReveal;

  // Optional local replay mode for Live Devtools ("Replay captured session so far").
  const [localReplayOpen, setLocalReplayOpen] = useState(false);
  const [localStep, setLocalStep] = useState<number | null>(null);
  const [localPlaying, setLocalPlaying] = useState(false);
  const [localSpeed, setLocalSpeed] = useState<ReplaySpeed>(1);
  const [localGhost, setLocalGhost] = useState(true);

  const flowModel = useMemo(
    () =>
      externalModel ??
      buildFlowModel({
        nodes,
        consoleMsg,
        networkMsg,
        consoleTextOf: consoleLineText,
      }),
    [externalModel, nodes, consoleMsg, networkMsg],
  );

  // Local replay autoplay timer (only active when no external replay controller is provided).
  useEffect(() => {
    if (externalReplay || !localPlaying) return undefined;
    const total = flowModel.playbackSteps.length;
    if (total === 0) {
      setLocalPlaying(false);
      return undefined;
    }
    const timer = window.setInterval(() => {
      setLocalStep((prev) => {
        const cur = prev == null ? 0 : prev;
        if (cur >= total - 1) {
          setLocalPlaying(false);
          return total - 1;
        }
        return cur + 1;
      });
    }, Math.round(1050 / localSpeed));
    return () => window.clearInterval(timer);
  }, [externalReplay, localPlaying, localSpeed, flowModel.playbackSteps.length]);

  const activeReplay = externalReplay;
  const effectiveCursorStep = activeReplay
    ? activeReplay.cursorStep
    : localReplayOpen
    ? localStep
    : null;
  const effectiveGhost = activeReplay ? activeReplay.ghostFuture : localGhost;
  const isReplaying = activeReplay
    ? activeReplay.cursorStep != null
    : localReplayOpen;

  const replaySlice = useMemo(
    () => sliceFlowAtStep(flowModel, effectiveCursorStep),
    [flowModel, effectiveCursorStep],
  );

  const openNodeTab = useCallback(
    (item: FlowNodeItem) => {
      tabs.openTab({
        kind: 'route',
        refId: item.node.id,
        title: item.title,
        subtitle: item.address || item.node.kind,
        status: item.status,
        nodeKey: item.node.address || item.node.name,
      });
    },
    [tabs],
  );

  const openApiTab = useCallback(
    (item: FlowNodeItem, apiId: string) => {
      const req = item.shortRequests.find((r) => r.id === apiId);
      if (!req) return;
      tabs.openTab({
        kind: 'network',
        refId: req.id,
        title: `${req.method} ${req.shortPath}`,
        subtitle: item.title,
        status: req.failed ? 'error' : 'ok',
      });
    },
    [tabs],
  );

  const openErrorTab = useCallback(
    (item: FlowNodeItem, errorId: string) => {
      const err = item.errors.find((e) => e.id === errorId);
      if (!err) return;
      tabs.openTab({
        kind: 'error',
        refId: err.id,
        title: err.text.split(':')[0].slice(0, 28) || 'Error',
        subtitle: item.title,
        status: 'error',
      });
    },
    [tabs],
  );

  const openRouteByNode = useCallback(
    (node: RouteNode) => {
      const found = flowModel.items.find((item) => item.node.id === node.id);
      if (found) openNodeTab(found);
      else {
        tabs.openTab({
          kind: 'route',
          refId: node.id,
          title: node.name || node.address || 'Page',
          subtitle: node.address || node.kind,
          nodeKey: node.address || node.name,
        });
      }
    },
    [flowModel.items, openNodeTab, tabs],
  );

  const inspectStep = useCallback(
    (step: FlowPlaybackStep) => {
      const item = flowModel.items.find((i) => i.node.id === step.nodeId);
      if (!item) return;
      if (step.kind === 'network') openApiTab(item, step.refId);
      else if (step.kind === 'error') openErrorTab(item, step.refId);
      else openNodeTab(item);
    },
    [flowModel.items, openApiTab, openErrorTab, openNodeTab],
  );

  if (!flowModel.items.length) return empty;

  const activeTab =
    !hideLocalTabBar && tabs.activeTabId
      ? tabs.tabs.find((t) => t.id === tabs.activeTabId) || null
      : null;

  return (
    <div className="flex h-full min-h-0 flex-col overflow-hidden">
      {/* Show local replay bar only when the host does not already render one */}
      {!externalReplay && localReplayOpen && (
        <FlowPlaybackBar
          steps={flowModel.playbackSteps}
          cursorStep={localStep}
          isPlaying={localPlaying}
          speed={localSpeed}
          ghostFuture={localGhost}
          onStepChange={(step) => {
            setLocalPlaying(false);
            setLocalStep(step);
          }}
          onTogglePlay={() => {
            if (localPlaying) setLocalPlaying(false);
            else {
              if (
                localStep == null ||
                localStep >= flowModel.playbackSteps.length - 1
              ) {
                setLocalStep(0);
              }
              setLocalPlaying(true);
            }
          }}
          onSpeedChange={setLocalSpeed}
          onToggleGhost={() => setLocalGhost((g) => !g)}
          onInspectStep={inspectStep}
          onExitReplay={() => {
            setLocalPlaying(false);
            setLocalReplayOpen(false);
            setLocalStep(null);
          }}
        />
      )}

      {!hideLocalTabBar && tabs.tabs.length > 0 && (
        <WorkspaceTabBar
          tabs={tabs.tabs}
          activeTabId={tabs.activeTabId}
          baseTab={{
            label: 'Flow Map',
            active: tabs.activeTabId == null,
            onSelect: () => tabs.focusTab(null),
          }}
          onFocusTab={tabs.focusTab}
          onCloseTab={tabs.closeTab}
          onCloseAll={tabs.closeAllTabs}
        />
      )}

      <div className="min-h-0 flex-1 overflow-hidden">
        {activeTab ? (
          <OpenedTabView
            tab={activeTab}
            nodes={nodes}
            console={consoleMsg}
            network={networkMsg}
            deviceId={deviceId}
            onSubTabChange={(subTab) => tabs.setTabSubTab(activeTab.id, subTab)}
            onRevealOnMap={(nodeId) => {
              tabs.focusTab(null);
              localTabs.requestReveal(nodeId);
            }}
            onBackToMap={() => tabs.focusTab(null)}
            onOpenRouteTab={openRouteByNode}
          />
        ) : (
          <FlowCanvas
            model={flowModel}
            replaySlice={replaySlice}
            isReplaying={isReplaying}
            ghostFuture={effectiveGhost}
            revealRequest={revealRequest}
            onClearReveal={clearReveal}
            onOpenNode={openNodeTab}
            onOpenApi={openApiTab}
            onOpenError={openErrorTab}
            replayActive={localReplayOpen}
            onToggleReplayMode={
              externalReplay
                ? undefined
                : () => {
                    setLocalReplayOpen((open) => {
                      const next = !open;
                      setLocalPlaying(false);
                      setLocalStep(next ? 0 : null);
                      return next;
                    });
                  }
            }
          />
        )}
      </div>
    </div>
  );
};
