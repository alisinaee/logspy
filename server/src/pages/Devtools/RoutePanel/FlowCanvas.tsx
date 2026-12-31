import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import clsx from 'clsx';
import {
  Maximize2,
  Minus,
  Play,
  Plus,
  Search,
} from 'lucide-react';
import { useTranslation } from 'react-i18next';
import type { RevealRequest } from '@/store/devtools-tabs';
import {
  formatDurationShort,
  type FlowModel,
  type FlowNodeItem,
  type FlowReplaySlice,
} from '@/utils/flow-map.js';
import { cullEdges, cullItems, visibleWorldRect } from '@/utils/flow-cull';
import { FlowMinimap } from './FlowMinimap';
import { FlowNodeCard } from './FlowNodeCard';

type FlowFilter = 'all' | 'errors' | 'failed-api' | 'modals';
type ViewMode = 'map' | 'list';

interface FlowCanvasProps {
  model: FlowModel;
  replaySlice: FlowReplaySlice;
  isReplaying: boolean;
  ghostFuture: boolean;
  revealRequest?: RevealRequest | null;
  onClearReveal?: () => void;
  onOpenNode: (item: FlowNodeItem) => void;
  onOpenApi: (item: FlowNodeItem, apiId: string) => void;
  onOpenError: (item: FlowNodeItem, errorId: string) => void;
  onToggleReplayMode?: () => void;
  replayActive?: boolean;
}

const statusDotClass = (status: FlowNodeItem['status']) => {
  if (status === 'error') return 'bg-destructive';
  if (status === 'warn') return 'bg-warning';
  return 'bg-success';
};

export const FlowCanvas = ({
  model,
  replaySlice,
  isReplaying,
  ghostFuture,
  revealRequest,
  onClearReveal,
  onOpenNode,
  onOpenApi,
  onOpenError,
  onToggleReplayMode,
  replayActive = false,
}: FlowCanvasProps) => {
  const { t } = useTranslation();
  const [filter, setFilter] = useState<FlowFilter>('all');
  const [query, setQuery] = useState('');
  const [viewMode, setViewMode] = useState<ViewMode>('map');
  const [zoom, setZoom] = useState(0.9);
  const [pan, setPan] = useState({ x: 24, y: 28 });
  const [viewport, setViewport] = useState({ width: 800, height: 480 });
  const [pulseNodeId, setPulseNodeId] = useState<string | null>(null);
  const viewportRef = useRef<HTMLDivElement>(null);
  const dragRef = useRef<{
    pointerId: number;
    startX: number;
    startY: number;
    basePanX: number;
    basePanY: number;
  } | null>(null);
  const lastRevealNonceRef = useRef<number>(0);
  const lastActiveNodeRef = useRef<string | null>(null);
  const didAutoFitRef = useRef(false);

  const normalizedQuery = query.trim().toLowerCase();

  // Draw only what is on screen. A long session has thousands of screens.
  const visibleRect = useMemo(
    () => visibleWorldRect(pan, zoom, viewport),
    [pan, zoom, viewport],
  );
  const visibleItems = useMemo(
    () => cullItems(model.items, visibleRect),
    [model.items, visibleRect],
  );
  const visibleEdges = useMemo(
    () => cullEdges(model.edges, visibleRect),
    [model.edges, visibleRect],
  );

  const matchesFilter = useCallback(
    (item: FlowNodeItem) => {
      if (filter === 'errors' && item.errors.length === 0) return false;
      if (filter === 'failed-api' && item.failedRequests.length === 0) {
        return false;
      }
      if (filter === 'modals' && !item.isModal) return false;
      if (normalizedQuery) {
        const hay = [
          item.title,
          item.address,
          item.node.operation,
          ...item.shortRequests.map((r) => `${r.method} ${r.shortPath}`),
          ...item.errors.map((e) => e.text),
        ]
          .join(' ')
          .toLowerCase();
        if (!hay.includes(normalizedQuery)) return false;
      }
      return true;
    },
    [filter, normalizedQuery],
  );

  // Measure viewport for minimap rectangle sync and auto-fit once on initial load.
  useEffect(() => {
    const el = viewportRef.current;
    if (!el || viewMode !== 'map') return;
    const update = () => {
      const vw = el.clientWidth || 800;
      const vh = el.clientHeight || 480;
      setViewport({ width: vw, height: vh });
      if (!didAutoFitRef.current && el.clientWidth > 0 && el.clientHeight > 0 && model.items.length > 0) {
        didAutoFitRef.current = true;
        const sx = (vw - 32) / Math.max(model.bounds.width, 1);
        const sy = (vh - 40) / Math.max(model.bounds.height, 1);
        const nextZoom = Math.max(0.35, Math.min(1.0, Math.min(sx, sy)));
        setZoom(nextZoom);
        setPan({
          x: Math.round((vw - model.bounds.width * nextZoom) / 2),
          y: Math.round(Math.max(16, (vh - model.bounds.height * nextZoom) / 2 - 12)),
        });
      }
    };
    update();
    if (typeof ResizeObserver === 'undefined') return undefined;
    const observer = new ResizeObserver(update);
    observer.observe(el);
    return () => observer.disconnect();
  }, [viewMode, model.items.length, model.bounds.width, model.bounds.height]);

  const centerWorldPoint = useCallback(
    (worldX: number, worldY: number, nextZoom = zoom) => {
      const el = viewportRef.current;
      const vw = el?.clientWidth || viewport.width;
      const vh = el?.clientHeight || viewport.height;
      setPan({
        x: Math.round(vw / 2 - worldX * nextZoom),
        y: Math.round(vh / 2 - worldY * nextZoom),
      });
    },
    [zoom, viewport.width, viewport.height],
  );

  const fitView = useCallback(() => {
    const el = viewportRef.current;
    const vw = el?.clientWidth || viewport.width;
    const vh = el?.clientHeight || viewport.height;
    const sx = (vw - 32) / Math.max(model.bounds.width, 1);
    const sy = (vh - 32) / Math.max(model.bounds.height, 1);
    const nextZoom = Math.max(0.35, Math.min(1.05, Math.min(sx, sy)));
    setZoom(nextZoom);
    setPan({
      x: Math.round((vw - model.bounds.width * nextZoom) / 2),
      y: Math.round(Math.max(20, (vh - model.bounds.height * nextZoom) / 2)),
    });
  }, [model.bounds.width, model.bounds.height, viewport.width, viewport.height]);

  // Handle Reveal-on-Map requests coming from opened tabs.
  useEffect(() => {
    if (!revealRequest || revealRequest.nonce === lastRevealNonceRef.current) {
      return undefined;
    }
    lastRevealNonceRef.current = revealRequest.nonce;
    const target = model.items.find(
      (item) => item.node.id === revealRequest.nodeId,
    );
    if (!target) {
      onClearReveal?.();
      return undefined;
    }
    setViewMode('map');
    setPulseNodeId(target.node.id);
    centerWorldPoint(target.x + target.w / 2, target.y + target.h / 2);
    const timer = window.setTimeout(() => {
      setPulseNodeId((cur) => (cur === target.node.id ? null : cur));
      onClearReveal?.();
    }, 2200);
    return () => window.clearTimeout(timer);
  }, [revealRequest, model.items, centerWorldPoint, onClearReveal]);

  // Smoothly auto-pan active replay step node into view while stepping/playing.
  useEffect(() => {
    if (!isReplaying || !replaySlice.activeNodeId || viewMode !== 'map') return;
    if (lastActiveNodeRef.current === replaySlice.activeNodeId) return;
    lastActiveNodeRef.current = replaySlice.activeNodeId;
    const target = model.items.find(
      (item) => item.node.id === replaySlice.activeNodeId,
    );
    if (!target) return;
    centerWorldPoint(target.x + target.w / 2, target.y + target.h / 2);
  }, [isReplaying, replaySlice.activeNodeId, model.items, viewMode, centerWorldPoint]);

  useEffect(() => {
    if (!isReplaying) lastActiveNodeRef.current = null;
  }, [isReplaying]);

  const onPanToWorld = useCallback(
    (worldX: number, worldY: number) => {
      centerWorldPoint(worldX, worldY);
    },
    [centerWorldPoint],
  );

  const visibleListItems = useMemo(
    () =>
      model.items.filter((item) => {
        if (isReplaying && !ghostFuture && !replaySlice.visitedNodeIds.has(item.node.id)) {
          return false;
        }
        return matchesFilter(item);
      }),
    [model.items, isReplaying, ghostFuture, replaySlice.visitedNodeIds, matchesFilter],
  );

  const filterChips: { id: FlowFilter; label: string }[] = [
    {
      id: 'all',
      label: `${t('devtool.flowMap.filterAll', { defaultValue: 'All' })} (${model.totals.nodes})`,
    },
    {
      id: 'errors',
      label: `${t('devtool.flowMap.filterErrors', { defaultValue: 'Errors' })} (${model.totals.errors})`,
    },
    {
      id: 'failed-api',
      label: `${t('devtool.flowMap.filterFailedApis', { defaultValue: 'Failed APIs' })} (${model.totals.failedRequests})`,
    },
    {
      id: 'modals',
      label: `${t('devtool.flowMap.filterModals', { defaultValue: 'Dialogs' })} (${model.totals.modals})`,
    },
  ];

  return (
    <div className="flex h-full min-h-0 flex-col">
      {/* Toolbar */}
      <div className="flex shrink-0 flex-wrap items-center justify-between gap-2 border-b border-border bg-card px-3 py-2">
        <div className="flex flex-wrap items-center gap-1.5">
          {filterChips.map((chip) => (
            <button
              key={chip.id}
              type="button"
              onClick={() => setFilter(chip.id)}
              className={clsx(
                'h-7 rounded-md border px-2 text-xs font-medium transition',
                filter === chip.id
                  ? 'border-primary bg-primary/15 text-foreground'
                  : 'border-border/60 bg-background text-muted-foreground hover:text-foreground',
              )}
            >
              {chip.label}
            </button>
          ))}
          <div className="relative">
            <Search
              aria-hidden
              className="pointer-events-none absolute top-1/2 left-2 size-3.5 -translate-y-1/2 text-muted-foreground"
            />
            <input
              type="search"
              value={query}
              onChange={(event) => setQuery(event.target.value)}
              placeholder={
                t('devtool.flowMap.searchPlaceholder', {
                  defaultValue: 'Filter screen, API, error…',
                })!
              }
              aria-label={
                t('devtool.flowMap.searchPlaceholder', {
                  defaultValue: 'Filter screen, API, error…',
                })!
              }
              className="h-7 w-52 max-w-full rounded-md border border-border/60 bg-background pr-2 pl-7 text-xs text-foreground outline-none placeholder:text-muted-foreground focus:border-primary"
            />
          </div>
        </div>

        <div className="flex items-center gap-1.5">
          {onToggleReplayMode && (
            <button
              type="button"
              onClick={onToggleReplayMode}
              className={clsx(
                'inline-flex h-7 items-center gap-1 rounded-md border px-2 text-xs font-medium transition',
                replayActive
                  ? 'border-primary bg-primary/15 text-foreground'
                  : 'border-border/60 bg-background text-muted-foreground hover:text-foreground',
              )}
            >
              <Play className="size-3" />
              <span>
                {t('devtool.flowMap.replay', { defaultValue: 'Replay' })}
              </span>
            </button>
          )}

          <div className="inline-flex overflow-hidden rounded-md border border-border/60 bg-background">
            {(['map', 'list'] as const).map((mode) => (
              <button
                key={mode}
                type="button"
                onClick={() => setViewMode(mode)}
                className={clsx(
                  'h-7 px-2.5 text-xs font-medium capitalize transition',
                  viewMode === mode
                    ? 'bg-accent text-foreground'
                    : 'text-muted-foreground hover:text-foreground',
                )}
              >
                {mode}
              </button>
            ))}
          </div>

          {viewMode === 'map' && (
            <>
              <div className="inline-flex items-center overflow-hidden rounded-md border border-border/60 bg-background">
                <button
                  type="button"
                  aria-label="Zoom out"
                  onClick={() =>
                    setZoom((z) => Math.max(0.35, Number((z - 0.15).toFixed(2))))
                  }
                  className="flex h-7 w-7 items-center justify-center text-foreground hover:bg-accent"
                >
                  <Minus className="size-3.5" />
                </button>
                <span className="min-w-[44px] text-center font-mono text-xs text-muted-foreground">
                  {Math.round(zoom * 100)}%
                </span>
                <button
                  type="button"
                  aria-label="Zoom in"
                  onClick={() =>
                    setZoom((z) => Math.min(1.6, Number((z + 0.15).toFixed(2))))
                  }
                  className="flex h-7 w-7 items-center justify-center text-foreground hover:bg-accent"
                >
                  <Plus className="size-3.5" />
                </button>
              </div>
              <button
                type="button"
                aria-label="Fit map to view"
                title="Fit to view"
                onClick={fitView}
                className="inline-flex h-7 items-center gap-1 rounded-md border border-border/60 bg-background px-2 text-xs text-foreground hover:bg-accent"
              >
                <Maximize2 className="size-3.5" />
                <span className="hidden sm:inline">Fit</span>
              </button>
            </>
          )}
        </div>
      </div>

      {viewMode === 'list' ? (
        <div className="min-h-0 flex-1 overflow-y-auto p-3 md:p-5">
          <div className="mx-auto flex max-w-4xl flex-col gap-2">
            {visibleListItems.length === 0 ? (
              <div className="p-8 text-center text-xs text-muted-foreground">
                {t('devtool.flowMap.noMatch', {
                  defaultValue: 'No steps match the active filter.',
                })}
              </div>
            ) : (
              visibleListItems.map((item) => {
                const visited = replaySlice.visitedNodeIds.has(item.node.id);
                const isActive =
                  isReplaying && replaySlice.activeNodeId === item.node.id;
                return (
                  <div
                    key={item.node.id}
                    style={{ opacity: visited ? 1 : 0.35 }}
                    className={clsx(
                      'flex flex-wrap items-center justify-between gap-2 rounded-lg border bg-card p-3',
                      item.isModal && 'ml-6 border-dashed',
                      isActive
                        ? 'border-primary ring-2 ring-primary/40'
                        : 'border-border/70',
                    )}
                  >
                    <div className="min-w-0 flex-1">
                      <div className="flex flex-wrap items-center gap-2">
                        <span
                          className={clsx(
                            'size-2 shrink-0 rounded-full',
                            statusDotClass(item.status),
                          )}
                          aria-hidden
                        />
                        <span className="truncate text-sm font-medium text-foreground">
                          {item.title}
                        </span>
                        {isActive && (
                          <span className="rounded bg-primary px-1.5 py-0.5 text-xs font-medium text-primary-foreground">
                            ACTIVE
                          </span>
                        )}
                        <span className="rounded border border-border/60 bg-background px-1.5 py-0.5 font-mono text-xs text-muted-foreground">
                          {item.node.operation}
                        </span>
                        {item.address && (
                          <span className="truncate font-mono text-xs text-muted-foreground">
                            {item.address}
                          </span>
                        )}
                      </div>
                    </div>

                    <div className="flex flex-wrap items-center gap-1.5">
                      {item.errors.length > 0 && (
                        <button
                          type="button"
                          onClick={() => onOpenError(item, item.errors[0].id)}
                          className="rounded border border-destructive/40 bg-destructive/15 px-2 py-1 text-xs font-medium text-destructive"
                        >
                          {`${item.errors.length} ${item.errors.length > 1 ? 'errors' : 'error'}`}
                        </button>
                      )}
                      {item.failedRequests.slice(0, 2).map((req) => (
                        <button
                          key={req.id}
                          type="button"
                          onClick={() => onOpenApi(item, String(req.id))}
                          className="rounded border border-destructive/40 bg-destructive/15 px-2 py-1 font-mono text-xs text-destructive"
                        >
                          {req.status || 'ERR'} {req.method}
                        </button>
                      ))}
                      <button
                        type="button"
                        onClick={() => onOpenNode(item)}
                        className="rounded border border-border bg-background px-2.5 py-1 text-xs font-medium hover:bg-accent"
                      >
                        Open tab
                      </button>
                    </div>
                  </div>
                );
              })
            )}
          </div>
        </div>
      ) : (
        <div
          ref={viewportRef}
          style={{
            backgroundImage:
              'radial-gradient(color-mix(in srgb, var(--border) 38%, transparent) 1px, transparent 1px)',
            backgroundSize: '20px 20px',
          }}
          className="relative min-h-0 flex-1 cursor-grab touch-none overflow-hidden select-none active:cursor-grabbing"
          onPointerDown={(event) => {
            dragRef.current = {
              pointerId: event.pointerId,
              startX: event.clientX,
              startY: event.clientY,
              basePanX: pan.x,
              basePanY: pan.y,
            };
          }}
          onPointerMove={(event) => {
            const drag = dragRef.current;
            if (!drag || drag.pointerId !== event.pointerId) return;
            const dx = event.clientX - drag.startX;
            const dy = event.clientY - drag.startY;
            if (Math.abs(dx) > 3 || Math.abs(dy) > 3) {
              if (!event.currentTarget.hasPointerCapture(event.pointerId)) {
                event.currentTarget.setPointerCapture(event.pointerId);
              }
              setPan({ x: drag.basePanX + dx, y: drag.basePanY + dy });
            }
          }}
          onPointerUp={() => {
            dragRef.current = null;
          }}
          onPointerCancel={() => {
            dragRef.current = null;
          }}
          onWheel={(event) => {
            event.preventDefault();
            if (event.ctrlKey || event.metaKey) {
              const delta = event.deltaY < 0 ? 0.08 : -0.08;
              setZoom((z) =>
                Math.max(0.35, Math.min(1.6, Number((z + delta).toFixed(2)))),
              );
            } else {
              setPan((p) => ({ x: p.x - event.deltaX, y: p.y - event.deltaY }));
            }
          }}
        >
          <div
            style={{
              width: model.bounds.width,
              height: model.bounds.height,
              transform: `translate(${pan.x}px, ${pan.y}px) scale(${zoom})`,
              transformOrigin: '0 0',
            }}
            className="relative will-change-transform"
          >
            <svg
              width={model.bounds.width}
              height={model.bounds.height}
              className="pointer-events-none absolute inset-0 overflow-visible"
              aria-hidden
            >
              <defs>
                <marker
                  id="flow-arrow"
                  markerWidth="8"
                  markerHeight="8"
                  refX="7"
                  refY="4"
                  orient="auto"
                >
                  <path d="M0,0 L8,4 L0,8 Z" fill="var(--border)" />
                </marker>
                <marker
                  id="flow-arrow-primary"
                  markerWidth="8"
                  markerHeight="8"
                  refX="7"
                  refY="4"
                  orient="auto"
                >
                  <path d="M0,0 L8,4 L0,8 Z" fill="var(--primary)" />
                </marker>
                <marker
                  id="flow-arrow-warn"
                  markerWidth="8"
                  markerHeight="8"
                  refX="7"
                  refY="4"
                  orient="auto"
                >
                  <path d="M0,0 L8,4 L0,8 Z" fill="var(--warning)" />
                </marker>
              </defs>
              {visibleEdges.map((edge) => {
                const toVisited = replaySlice.visitedNodeIds.has(edge.toId);
                if (isReplaying && !ghostFuture && !toVisited) return null;
                const opacity = toVisited ? 1 : 0.25;
                if (edge.kind === 'spine') {
                  const mx = (edge.x1 + edge.x2) / 2;
                  const path = `M ${edge.x1} ${edge.y1} C ${mx} ${edge.y1}, ${mx} ${edge.y2}, ${edge.x2 - 4} ${edge.y2}`;
                  const stroke =
                    toVisited && isReplaying
                      ? 'var(--primary)'
                      : 'var(--border)';
                  const marker =
                    toVisited && isReplaying
                      ? 'url(#flow-arrow-primary)'
                      : 'url(#flow-arrow)';
                  const delta = formatDurationShort(edge.deltaMs);
                  return (
                    <g key={edge.id} opacity={opacity}>
                      <path
                        d={path}
                        fill="none"
                        stroke={stroke}
                        strokeWidth={toVisited ? 2 : 1.6}
                        strokeDasharray={!toVisited ? '4 4' : undefined}
                        markerEnd={marker}
                      />
                      <rect
                        x={mx - 28}
                        y={edge.y1 - 24}
                        width={56}
                        height={18}
                        rx={4}
                        fill="var(--card)"
                        stroke="var(--border)"
                      />
                      <text
                        x={mx}
                        y={edge.y1 - 11}
                        textAnchor="middle"
                        fill="var(--muted-foreground)"
                        fontSize={12}
                        fontFamily="ui-monospace, monospace"
                      >
                        {edge.label.slice(0, 7)}
                      </text>
                      {delta && (
                        <text
                          x={mx}
                          y={edge.y1 + 20}
                          textAnchor="middle"
                          fill="var(--muted-foreground)"
                          fontSize={12}
                          fontFamily="ui-monospace, monospace"
                        >
                          {delta}
                        </text>
                      )}
                    </g>
                  );
                }
                const midY = (edge.y1 + edge.y2) / 2;
                return (
                  <g key={edge.id} opacity={opacity}>
                    <line
                      x1={edge.x1}
                      y1={edge.y1}
                      x2={edge.x2}
                      y2={edge.y2 - 4}
                      stroke="var(--warning)"
                      strokeWidth={1.6}
                      strokeDasharray="4 4"
                      markerEnd="url(#flow-arrow-warn)"
                    />
                    <rect
                      x={edge.x1 + 8}
                      y={midY - 9}
                      width={52}
                      height={18}
                      rx={4}
                      fill="var(--card)"
                      stroke="var(--warning)"
                      strokeOpacity={0.5}
                    />
                    <text
                      x={edge.x1 + 34}
                      y={midY + 4}
                      textAnchor="middle"
                      fill="var(--warning)"
                      fontSize={12}
                      fontFamily="ui-monospace, monospace"
                    >
                      {edge.label}
                    </text>
                  </g>
                );
              })}
            </svg>

            {visibleItems.map((item) => {
              const visited = replaySlice.visitedNodeIds.has(item.node.id);
              if (isReplaying && !ghostFuture && !visited) return null;
              const isActiveReplay =
                isReplaying && replaySlice.activeNodeId === item.node.id;
              const isPulsing = pulseNodeId === item.node.id;
              const dimmed = !visited || !matchesFilter(item);
              return (
                <FlowNodeCard
                  key={item.node.id}
                  item={item}
                  visited={visited}
                  isActiveReplay={isActiveReplay}
                  isPulsing={isPulsing}
                  dimmed={dimmed}
                  activeEventRefId={
                    isReplaying ? replaySlice.activeEventRefId : null
                  }
                  visitedApiIds={replaySlice.visitedApiIds}
                  visitedErrorIds={replaySlice.visitedErrorIds}
                  onOpenNode={onOpenNode}
                  onOpenApi={onOpenApi}
                  onOpenError={onOpenError}
                />
              );
            })}
          </div>

          <FlowMinimap
            items={model.items}
            bounds={model.bounds}
            viewport={viewport}
            panX={pan.x}
            panY={pan.y}
            zoom={zoom}
            replaySlice={replaySlice}
            ghostFuture={ghostFuture}
            isReplaying={isReplaying}
            matchesFilter={matchesFilter}
            onPanToWorld={onPanToWorld}
          />
        </div>
      )}
    </div>
  );
};
