import type { SpyConsole } from '@huolala-tech/page-spy-types';
import type { ResolvedNetworkInfo } from '@/utils';

export interface FlowRouteNode {
  id: string;
  time: number;
  operation: string;
  kind: 'page' | 'dialog' | 'sheet' | string;
  name: string;
  address: string;
  jsonUrl: string;
  quiet?: boolean;
  first?: boolean;
  from?: string;
  sourceIndex?: number;
}

export interface FlowInteraction {
  kind: string;
  label: string;
  target: string;
  time: number;
}

export interface FlowErrorItem {
  id: string;
  time: number;
  text: string;
  entry: SpyConsole.DataItem;
}

export interface FlowRequestItem {
  id: string;
  method: string;
  shortPath: string;
  status: number | string;
  failed: boolean;
  startTime: number;
  row: ResolvedNetworkInfo;
}

export interface FlowNodeItem {
  node: FlowRouteNode;
  parentPageId: string | null;
  isModal: boolean;
  span: {
    start: number;
    end: number;
    startIndex: number;
    endIndex: number;
  };
  consoleRows: SpyConsole.DataItem[];
  networkRows: ResolvedNetworkInfo[];
  errors: FlowErrorItem[];
  warns: SpyConsole.DataItem[];
  failedRequests: ResolvedNetworkInfo[];
  shortRequests: FlowRequestItem[];
  interactions: FlowInteraction[];
  durationMs: number | null;
  status: 'error' | 'warn' | 'ok';
  title: string;
  address: string;
  time: number;
  x: number;
  y: number;
  w: number;
  h: number;
}

export interface FlowEdge {
  id: string;
  kind: 'spine' | 'branch';
  fromId: string;
  toId: string;
  x1: number;
  y1: number;
  x2: number;
  y2: number;
  label: string;
  deltaMs: number | null;
}

export interface FlowPlaybackStep {
  index: number;
  kind: 'route' | 'network' | 'error' | 'interaction';
  time: number;
  nodeId: string;
  refId: string;
  title: string;
  label: string;
  severity: 'info' | 'ok' | 'warning' | 'error';
}

export interface FlowModel {
  items: FlowNodeItem[];
  edges: FlowEdge[];
  bounds: { width: number; height: number };
  playbackSteps: FlowPlaybackStep[];
  totals: {
    nodes: number;
    pages: number;
    modals: number;
    errors: number;
    warns: number;
    requests: number;
    failedRequests: number;
  };
}

export interface FlowReplaySlice {
  isFull: boolean;
  activeStep: FlowPlaybackStep | null;
  activeNodeId: string | null;
  activeEventRefId: string | null;
  activeTime: number;
  visitedNodeIds: Set<string>;
  visitedApiIds: Set<string>;
  visitedErrorIds: Set<string>;
}

export const FLOW_LAYOUT: {
  nodeWidth: number;
  pageHeight: number;
  modalHeight: number;
  gapX: number;
  gapY: number;
  branchGapY: number;
  padX: number;
  padY: number;
};

export function extractConsoleText(item: SpyConsole.DataItem): string;

export function parseInteractionMarker(
  text: string,
): FlowInteraction | null;

export function routeTitleOf(node: FlowRouteNode): string;

export function routeAddressOf(node: FlowRouteNode): string;

export function formatDurationShort(ms: number | null | undefined): string;

export function buildFlowModel(args: {
  nodes?: FlowRouteNode[];
  consoleMsg?: SpyConsole.DataItem[];
  networkMsg?: ResolvedNetworkInfo[];
  consoleTextOf?: (item: SpyConsole.DataItem) => string;
}): FlowModel;

export function sliceFlowAtStep(
  model: FlowModel,
  stepIndex: number | null | undefined,
): FlowReplaySlice;

export function findStepForTime(
  steps: FlowPlaybackStep[],
  timeMs: number,
): number;

export function findStepForRef(
  steps: FlowPlaybackStep[],
  target: {
    kind?: string;
    refId?: string | number | null;
    nodeId?: string | null;
    time?: number;
  },
): number;
