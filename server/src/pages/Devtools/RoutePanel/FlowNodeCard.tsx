import clsx from 'clsx';
import { memo, useRef } from 'react';
import {
  formatDurationShort,
  type FlowNodeItem,
} from '@/utils/flow-map.js';

interface FlowNodeCardProps {
  item: FlowNodeItem;
  visited: boolean;
  isActiveReplay: boolean;
  isPulsing: boolean;
  dimmed: boolean;
  activeEventRefId: string | null;
  visitedApiIds: Set<string>;
  visitedErrorIds: Set<string>;
  onOpenNode: (item: FlowNodeItem) => void;
  onOpenApi: (item: FlowNodeItem, apiId: string) => void;
  onOpenError: (item: FlowNodeItem, errorId: string) => void;
}

const statusDotClass = (status: FlowNodeItem['status']) => {
  if (status === 'error') return 'bg-destructive';
  if (status === 'warn') return 'bg-warning';
  return 'bg-success';
};

export const FlowNodeCard = memo(
  ({
    item,
    visited,
    isActiveReplay,
    isPulsing,
    dimmed,
    activeEventRefId,
    visitedApiIds,
    visitedErrorIds,
    onOpenNode,
    onOpenApi,
    onOpenError,
  }: FlowNodeCardProps) => {
    const startPos = useRef<{ x: number; y: number } | null>(null);

    const borderClass = isActiveReplay
      ? 'border-primary ring-2 ring-primary/50 shadow-lg'
      : isPulsing
      ? 'border-primary ring-4 ring-primary/40 shadow-lg'
      : item.status === 'error' && visited
      ? 'border-destructive/80'
      : item.isModal
      ? 'border-warning/75'
      : 'border-border';

    const durationLabel = formatDurationShort(item.durationMs) || item.node.operation;
    const firstError = item.errors[0];
    const hasActiveError = item.errors.some(
      (err) => err.id === activeEventRefId,
    );
    const hasVisitedError = item.errors.some((err) =>
      visitedErrorIds.has(err.id),
    );
    const topApis = item.shortRequests.slice(0, 2);
    const extraApis = item.shortRequests.length - topApis.length;

    return (
      <div
        role="button"
        tabIndex={0}
        data-flow-node-id={item.node.id}
        style={{
          left: item.x,
          top: item.y,
          width: item.w,
          minHeight: item.h,
          opacity: dimmed ? 0.25 : 1,
        }}
        onPointerDown={(event) => {
          startPos.current = { x: event.clientX, y: event.clientY };
        }}
        onClick={(event) => {
          const origin = startPos.current;
          startPos.current = null;
          if (
            origin &&
            (Math.abs(event.clientX - origin.x) > 5 ||
              Math.abs(event.clientY - origin.y) > 5)
          ) {
            return;
          }
          onOpenNode(item);
        }}
        onKeyDown={(event) => {
          // The error and request buttons inside answer their own keys.
          if (event.target !== event.currentTarget) return;
          if (event.key === 'Enter' || event.key === ' ') {
            event.preventDefault();
            onOpenNode(item);
          }
        }}
        className={clsx(
          'absolute flex cursor-pointer flex-col rounded-xl border bg-card p-2.5 text-left shadow-sm transition-all select-none hover:shadow-md focus-visible:ring-2 focus-visible:ring-ring focus-visible:outline-none',
          !visited && 'border-dashed',
          borderClass,
          isPulsing && 'animate-pulse',
        )}
      >
        <div className="flex items-start justify-between gap-2">
          <div className="min-w-0 flex-1">
            <div className="flex items-center gap-1.5">
              <span
                className={clsx(
                  'size-2 shrink-0 rounded-full',
                  statusDotClass(item.status),
                )}
                aria-hidden
              />
              <span className="truncate text-sm font-semibold text-foreground">
                {item.title}
              </span>
            </div>
            <div className="truncate font-mono text-xs text-muted-foreground">
              {item.address || item.node.kind}
            </div>
          </div>
          {isActiveReplay ? (
            <span className="shrink-0 rounded bg-primary px-1.5 py-0.5 text-xs font-semibold text-primary-foreground">
              ACTIVE
            </span>
          ) : (
            <span className="shrink-0 rounded border border-border/60 bg-background px-1.5 py-0.5 font-mono text-xs text-muted-foreground">
              {durationLabel}
            </span>
          )}
        </div>

        <div className="mt-2 flex flex-wrap items-center gap-1">
          {firstError && (
            <button
              type="button"
              style={{ opacity: hasVisitedError ? 1 : 0.4 }}
              onClick={(event) => {
                event.stopPropagation();
                onOpenError(item, firstError.id);
              }}
              className={clsx(
                'inline-flex items-center gap-1 rounded border border-destructive/50 bg-destructive/15 px-1.5 py-0.5 text-xs font-medium text-destructive transition hover:bg-destructive/25',
                hasActiveError && 'ring-2 ring-primary',
              )}
            >
              <span aria-hidden>●</span>
              <span>
                {`${item.errors.length} ${item.errors.length > 1 ? 'errors' : 'error'}`}
              </span>
            </button>
          )}
          {item.warns.length > 0 && (
            <span className="inline-flex items-center rounded border border-warning/40 bg-warning/15 px-1.5 py-0.5 text-xs text-warning">
              {item.warns.length} warn
            </span>
          )}
          {item.failedRequests.length > 0 && (
            <span className="inline-flex items-center rounded border border-destructive/50 bg-destructive/15 px-1.5 py-0.5 text-xs font-medium text-destructive">
              {item.failedRequests.length} failed
            </span>
          )}
          {item.status === 'ok' && (
            <span className="inline-flex items-center rounded border border-success/40 bg-success/15 px-1.5 py-0.5 text-xs text-success">
              healthy
            </span>
          )}
          {item.node.first && (
            <span className="inline-flex items-center rounded border border-border/60 bg-background px-1.5 py-0.5 text-xs text-muted-foreground">
              start
            </span>
          )}
        </div>

        {topApis.length > 0 && (
          <div className="mt-2 flex flex-col gap-1">
            {topApis.map((req) => {
              const apiVisited = visitedApiIds.has(req.id);
              const apiActive = activeEventRefId === req.id;
              return (
                <button
                  key={req.id}
                  type="button"
                  title={`${req.method} ${req.shortPath}`}
                  style={{ opacity: apiVisited ? 1 : 0.4 }}
                  onClick={(event) => {
                    event.stopPropagation();
                    onOpenApi(item, req.id);
                  }}
                  className={clsx(
                    'flex w-full items-center justify-between gap-1.5 rounded border px-1.5 py-0.5 text-left font-mono text-xs transition hover:opacity-90',
                    req.failed
                      ? 'border-destructive/50 bg-destructive/12 text-destructive'
                      : 'border-border/60 bg-background text-foreground',
                    apiActive && 'ring-2 ring-primary',
                  )}
                >
                  <span className="truncate">
                    {req.method} {req.shortPath}
                  </span>
                  <span className="shrink-0 font-semibold">
                    {req.status == null || req.status === '' ? '…' : req.status}
                  </span>
                </button>
              );
            })}
            {extraApis > 0 && (
              <div className="px-1 font-mono text-xs text-muted-foreground">
                +{extraApis} more request{extraApis > 1 ? 's' : ''}
              </div>
            )}
          </div>
        )}

        {item.interactions.length > 0 && (
          <div className="mt-1.5 truncate rounded bg-primary/15 px-1.5 py-0.5 text-xs text-primary-text">
            {item.interactions[0].kind}: {item.interactions[0].label || item.interactions[0].target}
          </div>
        )}
      </div>
    );
  },
);
