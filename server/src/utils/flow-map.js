/**
 * Builds an interactive schematic flow model, corner minimap geometry, and
 * synchronized step-by-step replay timeline from existing route-trace nodes,
 * console entries, and network requests.
 *
 * Pure ESM JavaScript so `flow-map.selftest.mjs` can run it directly in Node.
 */

import { isClosing, routeWindow } from './route-trace.js';
import {
  isFailed,
  methodLabel,
  requestName,
} from '../components/NetworkTable/request-info.js';

export const FLOW_LAYOUT = {
  nodeWidth: 248,
  pageHeight: 164,
  modalHeight: 132,
  gapX: 72,
  gapY: 52,
  branchGapY: 28,
  padX: 48,
  padY: 44,
};

const MAX_TOTAL_REQUESTS_FOR_ALL_HEALTHY_STEPS = 60;
const MAX_HEALTHY_STEPS_PER_NODE = 4;

const partText = (value) => {
  if (typeof value === 'string') return value;
  if (typeof value === 'number' || typeof value === 'boolean') {
    return String(value);
  }
  return '';
};

/** Extracts printable, ANSI-stripped text from a console item. */
export const extractConsoleText = (item) => {
  const fromLogs =
    item?.logs?.map((log) => partText(log?.value)).join(' ') || '';
  const raw = fromLogs.trim()
    ? fromLogs
    : typeof item?.message === 'string'
    ? item.message
    : '';
  return raw.replace(/\u001b\[[0-9;]*[a-zA-Z]/g, '').trim();
};

/**
 * Forward-compatible parser for optional Phase-2 SDK interaction markers:
 * `[INTERACTION]\x1f<kind>\x1f<label>\x1f<target>\x1f<time in ms>`
 */
export const parseInteractionMarker = (text) => {
  if (typeof text !== 'string' || !text.startsWith('[INTERACTION]\x1f')) {
    return null;
  }
  const parts = text.split('\x1f');
  if (parts.length < 3) return null;
  const kind = parts[1] || 'tap';
  const label = parts[2] || '';
  const target = parts[3] || '';
  const time = Number(parts[4]) || 0;
  if (!label && !target) return null;
  return { kind, label, target, time };
};

export const routeTitleOf = (node) =>
  node?.name ||
  node?.address ||
  (node?.kind === 'sheet'
    ? 'Bottom sheet'
    : node?.kind === 'dialog'
    ? 'Dialog'
    : 'Page');

export const routeAddressOf = (node) => {
  const title = routeTitleOf(node);
  return node?.address && node.address !== title ? node.address : '';
};

export const formatDurationShort = (ms) => {
  if (ms == null || !Number.isFinite(ms) || ms < 0) return '';
  if (ms < 1000) return `${Math.round(ms)}ms`;
  const seconds = ms / 1000;
  if (seconds < 60) {
    return `${seconds >= 10 ? Math.round(seconds) : seconds.toFixed(1)}s`;
  }
  const mins = Math.floor(seconds / 60);
  const rem = Math.round(seconds % 60);
  return `${mins}m ${String(rem).padStart(2, '0')}s`;
};

const shortErrorTitle = (text) => {
  const clean = String(text || 'Error').trim();
  const firstLine = clean.split('\n')[0];
  return firstLine.length > 72 ? `${firstLine.slice(0, 71)}…` : firstLine;
};

/**
 * Builds the correlated schematic graph and replay timeline.
 *
 * @param {object} args
 * @param {Array<any>} args.nodes - Route nodes from `buildRouteTrace` / `routesFromConsole`
 * @param {Array<any>} args.consoleMsg - Console entries
 * @param {Array<any>} args.networkMsg - Network requests
 * @param {(item: any) => string} [args.consoleTextOf] - Optional text extractor
 */
export function buildFlowModel({
  nodes = [],
  consoleMsg = [],
  networkMsg = [],
  consoleTextOf = extractConsoleText,
} = {}) {
  const visibleNodes = nodes.filter(
    (node) => node && !node.quiet && !isClosing(node.operation),
  );

  if (!visibleNodes.length) {
    return {
      items: [],
      edges: [],
      bounds: { width: 600, height: 360 },
      playbackSteps: [],
      totals: {
        nodes: 0,
        pages: 0,
        modals: 0,
        errors: 0,
        warns: 0,
        requests: 0,
        failedRequests: 0,
      },
    };
  }

  // Assign dialog/sheet nodes under the most recent visible page node.
  const spineItems = [];
  const childrenByParent = new Map();
  let lastPageId = null;

  const enriched = visibleNodes.map((node) => {
    const span = routeWindow(nodes, node.id);
    const consoleRows = consoleMsg.slice(span.startIndex, span.endIndex);
    const networkRows =
      visibleNodes.length === 1 && !(span.start > 0)
        ? networkMsg.slice()
        : networkMsg.filter((item) => {
            const time = Number(item.startTime) || 0;
            return time >= span.start && time < span.end;
          });

    const errors = [];
    const warns = [];
    const interactions = [];
    consoleRows.forEach((entry, idx) => {
      const text = consoleTextOf(entry);
      if (entry.logType === 'error') {
        errors.push({
          id: String(entry.id ?? `${node.id}-err-${idx}`),
          time: Number(entry.time) || Number(node.time) || 0,
          text,
          entry,
        });
      } else if (entry.logType === 'warn') {
        warns.push(entry);
      }
      const interaction = parseInteractionMarker(text);
      if (interaction) {
        interactions.push({
          ...interaction,
          time: interaction.time || Number(entry.time) || 0,
        });
      }
    });

    const failedRequests = networkRows.filter((row) => isFailed(row));
    const sortedRequests = [...networkRows].sort((a, b) => {
      const af = isFailed(a) ? 0 : 1;
      const bf = isFailed(b) ? 0 : 1;
      if (af !== bf) return af - bf;
      return (Number(a.startTime) || 0) - (Number(b.startTime) || 0);
    });

    const shortRequests = sortedRequests.map((row) => ({
      id: String(row.id),
      method: methodLabel(row) || 'GET',
      shortPath: requestName(row.url).name || String(row.url || ''),
      status: row.status,
      failed: isFailed(row),
      startTime: Number(row.startTime) || 0,
      row,
    }));

    const durationMs =
      Number.isFinite(span.end) && Number(node.time) > 0
        ? Math.max(0, span.end - Number(node.time))
        : null;

    const status =
      errors.length > 0 || failedRequests.length > 0
        ? 'error'
        : warns.length > 0
        ? 'warn'
        : 'ok';

    const isModal = node.kind === 'dialog' || node.kind === 'sheet';
    let parentPageId = null;
    if (isModal && lastPageId) {
      parentPageId = lastPageId;
      const kids = childrenByParent.get(lastPageId) || [];
      kids.push(node.id);
      childrenByParent.set(lastPageId, kids);
    } else {
      lastPageId = node.id;
      spineItems.push(node.id);
    }

    return {
      node,
      parentPageId,
      isModal,
      span,
      consoleRows,
      networkRows,
      errors,
      warns,
      failedRequests,
      shortRequests,
      interactions,
      durationMs,
      status,
      title: routeTitleOf(node),
      address: routeAddressOf(node),
      time: Number(node.time) || 0,
      x: 0,
      y: 0,
      w: FLOW_LAYOUT.nodeWidth,
      h: isModal ? FLOW_LAYOUT.modalHeight : FLOW_LAYOUT.pageHeight,
    };
  });

  const byId = new Map(enriched.map((item) => [item.node.id, item]));
  const items = [];
  const edges = [];
  let maxBottom = FLOW_LAYOUT.padY + FLOW_LAYOUT.pageHeight;

  spineItems.forEach((id, index) => {
    const item = byId.get(id);
    const x =
      FLOW_LAYOUT.padX + index * (FLOW_LAYOUT.nodeWidth + FLOW_LAYOUT.gapX);
    const y = FLOW_LAYOUT.padY;
    item.x = x;
    item.y = y;
    items.push(item);

    if (index > 0) {
      const prev = byId.get(spineItems[index - 1]);
      const deltaMs =
        item.time > 0 && prev.time > 0 && item.time >= prev.time
          ? item.time - prev.time
          : null;
      edges.push({
        id: `edge-${prev.node.id}-${item.node.id}`,
        kind: 'spine',
        fromId: prev.node.id,
        toId: item.node.id,
        x1: prev.x + prev.w,
        y1: prev.y + prev.h / 2,
        x2: item.x,
        y2: item.y + item.h / 2,
        label: item.node.operation || 'open',
        deltaMs,
      });
    }

    const kids = childrenByParent.get(id) || [];
    kids.forEach((kidId, kidIndex) => {
      const kid = byId.get(kidId);
      const ky =
        y +
        item.h +
        FLOW_LAYOUT.gapY +
        kidIndex * (FLOW_LAYOUT.modalHeight + FLOW_LAYOUT.branchGapY);
      kid.x = x;
      kid.y = ky;
      items.push(kid);
      const prevKid = kidIndex > 0 ? byId.get(kids[kidIndex - 1]) : null;
      edges.push({
        id: `edge-${prevKid ? prevKid.node.id : item.node.id}-${kid.node.id}`,
        kind: 'branch',
        fromId: prevKid ? prevKid.node.id : item.node.id,
        toId: kid.node.id,
        x1: x + FLOW_LAYOUT.nodeWidth / 2,
        y1: prevKid ? prevKid.y + prevKid.h : y + item.h,
        x2: x + FLOW_LAYOUT.nodeWidth / 2,
        y2: ky,
        label: kid.node.kind || 'dialog',
        deltaMs: null,
      });
      maxBottom = Math.max(maxBottom, ky + kid.h);
    });
  });

  const width = Math.max(
    600,
    FLOW_LAYOUT.padX * 2 +
      spineItems.length * FLOW_LAYOUT.nodeWidth +
      Math.max(0, spineItems.length - 1) * FLOW_LAYOUT.gapX,
  );
  const height = Math.max(360, maxBottom + FLOW_LAYOUT.padY + 24);

  // Build chronological replay steps across routes, APIs, errors, and optional interactions.
  const totalRequests = enriched.reduce(
    (sum, item) => sum + item.networkRows.length,
    0,
  );
  const capHealthy = totalRequests > MAX_TOTAL_REQUESTS_FOR_ALL_HEALTHY_STEPS;

  const rawSteps = [];
  let seq = 0;
  enriched.forEach((item) => {
    rawSteps.push({
      seq: seq++,
      kind: 'route',
      time: item.time,
      nodeId: item.node.id,
      refId: item.node.id,
      title: item.title,
      label: `${item.node.operation || 'open'} ${item.node.kind || 'page'} ${
        item.title
      }`,
      severity: 'info',
    });

    let healthyCount = 0;
    item.shortRequests.forEach((req) => {
      if (!req.failed) {
        if (capHealthy && healthyCount >= MAX_HEALTHY_STEPS_PER_NODE) return;
        healthyCount += 1;
      }
      const statusText =
        req.status == null || req.status === '' ? 'pending' : String(req.status);
      rawSteps.push({
        seq: seq++,
        kind: 'network',
        time: req.startTime || item.time,
        nodeId: item.node.id,
        refId: req.id,
        title: item.title,
        label: `${req.method} ${req.shortPath} → ${statusText}`,
        severity: req.failed ? 'warning' : 'ok',
      });
    });

    item.errors.forEach((err) => {
      rawSteps.push({
        seq: seq++,
        kind: 'error',
        time: err.time || item.time,
        nodeId: item.node.id,
        refId: err.id,
        title: item.title,
        label: shortErrorTitle(err.text),
        severity: 'error',
      });
    });
  });

  rawSteps.sort((a, b) => {
    if (a.time !== b.time) return a.time - b.time;
    return a.seq - b.seq;
  });

  const playbackSteps = rawSteps.map(({ seq: _seq, ...step }, index) => ({
    ...step,
    index,
  }));

  const totals = {
    nodes: items.length,
    pages: spineItems.length,
    modals: items.length - spineItems.length,
    errors: enriched.reduce((sum, item) => sum + item.errors.length, 0),
    warns: enriched.reduce((sum, item) => sum + item.warns.length, 0),
    requests: totalRequests,
    failedRequests: enriched.reduce(
      (sum, item) => sum + item.failedRequests.length,
      0,
    ),
  };

  return {
    items,
    edges,
    bounds: { width, height },
    playbackSteps,
    totals,
  };
}

/**
 * Returns visited/active visibility sets for the given replay step index.
 * When `stepIndex` is null/undefined or at the end, `isFull` is true.
 */
export function sliceFlowAtStep(model, stepIndex) {
  const steps = model?.playbackSteps || [];
  const items = model?.items || [];

  const allNodes = new Set(items.map((item) => item.node.id));
  const allApis = new Set(
    items.flatMap((item) => item.shortRequests.map((req) => req.id)),
  );
  const allErrors = new Set(
    items.flatMap((item) => item.errors.map((err) => err.id)),
  );

  if (
    stepIndex == null ||
    steps.length === 0 ||
    stepIndex >= steps.length - 1
  ) {
    return {
      isFull: true,
      activeStep: steps.length ? steps[steps.length - 1] : null,
      activeNodeId: null,
      activeEventRefId: null,
      activeTime: Number.POSITIVE_INFINITY,
      visitedNodeIds: allNodes,
      visitedApiIds: allApis,
      visitedErrorIds: allErrors,
    };
  }

  const clamped = Math.max(0, stepIndex);
  const activeStep = steps[clamped];
  const activeTime = activeStep.time || 0;
  const visitedNodeIds = new Set();
  const visitedApiIds = new Set();
  const visitedErrorIds = new Set();

  for (let i = 0; i <= clamped; i += 1) {
    const step = steps[i];
    visitedNodeIds.add(step.nodeId);
    if (step.kind === 'network') visitedApiIds.add(step.refId);
    if (step.kind === 'error') visitedErrorIds.add(step.refId);
  }

  // Also mark passive requests/errors already started on visited nodes up to activeTime.
  if (activeTime > 0) {
    items.forEach((item) => {
      if (!visitedNodeIds.has(item.node.id)) return;
      item.shortRequests.forEach((req) => {
        if (req.startTime > 0 && req.startTime <= activeTime) {
          visitedApiIds.add(req.id);
        }
      });
      item.errors.forEach((err) => {
        if (err.time > 0 && err.time <= activeTime) {
          visitedErrorIds.add(err.id);
        }
      });
    });
  }

  return {
    isFull: false,
    activeStep,
    activeNodeId: activeStep.nodeId,
    activeEventRefId: activeStep.kind !== 'route' ? activeStep.refId : null,
    activeTime,
    visitedNodeIds,
    visitedApiIds,
    visitedErrorIds,
  };
}

/** Finds the latest step index whose timestamp is <= timeMs. */
export function findStepForTime(steps, timeMs) {
  if (!steps?.length) return -1;
  const target = Number(timeMs) || 0;
  let found = 0;
  for (let i = 0; i < steps.length; i += 1) {
    if ((steps[i].time || 0) <= target) found = i;
    else break;
  }
  return found;
}

/**
 * Finds the best matching replay step for a clicked route, network request,
 * or console item.
 */
export function findStepForRef(steps, { kind, refId, nodeId, time } = {}) {
  if (!steps?.length) return -1;
  if (kind && refId != null) {
    const exact = steps.findIndex(
      (step) => step.kind === kind && String(step.refId) === String(refId),
    );
    if (exact >= 0) return exact;
  }
  if (refId != null) {
    const byRef = steps.findIndex(
      (step) => String(step.refId) === String(refId),
    );
    if (byRef >= 0) return byRef;
  }
  const targetTime = Number(time) || 0;
  if (nodeId) {
    let best = -1;
    let first = -1;
    steps.forEach((step, idx) => {
      if (step.nodeId !== nodeId) return;
      if (first < 0) first = idx;
      if (targetTime > 0 && (step.time || 0) <= targetTime) best = idx;
    });
    if (best >= 0) return best;
    if (first >= 0) return first;
  }
  if (targetTime > 0) return findStepForTime(steps, targetTime);
  return 0;
}
