import { useCallback, useRef, useState } from 'react';
import { useTranslation } from 'react-i18next';
import clsx from 'clsx';
import type {
  FlowNodeItem,
  FlowReplaySlice,
} from '@/utils/flow-map.js';

interface FlowMinimapProps {
  items: FlowNodeItem[];
  bounds: { width: number; height: number };
  viewport: { width: number; height: number };
  panX: number;
  panY: number;
  zoom: number;
  replaySlice: FlowReplaySlice;
  ghostFuture: boolean;
  isReplaying: boolean;
  matchesFilter: (item: FlowNodeItem) => boolean;
  onPanToWorld: (worldX: number, worldY: number) => void;
}

const MINI_W = 200;
const MINI_H = 116;
const PAD = 6;

export const FlowMinimap = ({
  items,
  bounds,
  viewport,
  panX,
  panY,
  zoom,
  replaySlice,
  ghostFuture,
  isReplaying,
  matchesFilter,
  onPanToWorld,
}: FlowMinimapProps) => {
  const { t } = useTranslation();
  const [mobileOpen, setMobileOpen] = useState(false);
  const svgRef = useRef<SVGSVGElement>(null);
  const draggingRef = useRef(false);

  const scale = Math.min(
    (MINI_W - PAD * 2) / Math.max(bounds.width, 1),
    (MINI_H - PAD * 2) / Math.max(bounds.height, 1),
  );
  const offsetX = (MINI_W - bounds.width * scale) / 2;
  const offsetY = (MINI_H - bounds.height * scale) / 2;

  const panFromClient = useCallback(
    (clientX: number, clientY: number) => {
      const svg = svgRef.current;
      if (!svg) return;
      const rect = svg.getBoundingClientRect();
      const worldX = (clientX - rect.left - offsetX) / Math.max(scale, 0.0001);
      const worldY = (clientY - rect.top - offsetY) / Math.max(scale, 0.0001);
      onPanToWorld(worldX, worldY);
    },
    [offsetX, offsetY, scale, onPanToWorld],
  );

  const vx = (-panX / Math.max(zoom, 0.01)) * scale + offsetX;
  const vy = (-panY / Math.max(zoom, 0.01)) * scale + offsetY;
  const vw = Math.max(12, (viewport.width / Math.max(zoom, 0.01)) * scale);
  const vh = Math.max(10, (viewport.height / Math.max(zoom, 0.01)) * scale);

  return (
    <div
      className="absolute right-3 bottom-3 z-20 flex flex-col items-end gap-1.5"
      onPointerDown={(event) => event.stopPropagation()}
    >
      <button
        type="button"
        onClick={() => setMobileOpen((open) => !open)}
        className="rounded-md border border-border bg-card px-2 py-1 text-xs font-medium text-muted-foreground shadow-sm hover:text-foreground md:hidden"
      >
        {mobileOpen
          ? t('devtool.flowMap.hideMinimap', { defaultValue: 'Hide map' })
          : t('devtool.flowMap.showMinimap', { defaultValue: 'Minimap' })}
      </button>

      <div
        className={clsx(
          'flex-col overflow-hidden rounded-lg border border-border bg-card/95 shadow-lg backdrop-blur-xs md:flex',
          mobileOpen ? 'flex' : 'hidden',
        )}
      >
        <div className="flex items-center justify-between border-b border-border/60 px-2 py-1 text-xs text-muted-foreground">
          <span className="font-medium">
            {t('devtool.flowMap.minimap', { defaultValue: 'Minimap' })}
          </span>
          <span className="font-mono">
            {replaySlice.visitedNodeIds.size}/{items.length}
          </span>
        </div>
        <svg
          ref={svgRef}
          width={MINI_W}
          height={MINI_H}
          role="img"
          aria-label={
            t('devtool.flowMap.minimapAria', {
              defaultValue: 'Interactive flow minimap',
            })!
          }
          className="cursor-grab touch-none bg-background active:cursor-grabbing"
          onPointerDown={(event) => {
            event.stopPropagation();
            draggingRef.current = true;
            event.currentTarget.setPointerCapture(event.pointerId);
            panFromClient(event.clientX, event.clientY);
          }}
          onPointerMove={(event) => {
            if (!draggingRef.current) return;
            panFromClient(event.clientX, event.clientY);
          }}
          onPointerUp={() => {
            draggingRef.current = false;
          }}
          onPointerCancel={() => {
            draggingRef.current = false;
          }}
        >
          {items.map((item) => {
            const visited = replaySlice.visitedNodeIds.has(item.node.id);
            if (isReplaying && !ghostFuture && !visited) return null;
            const isActive =
              isReplaying && replaySlice.activeNodeId === item.node.id;
            const fill =
              item.status === 'error' && visited
                ? 'var(--destructive)'
                : item.isModal || item.status === 'warn'
                ? 'var(--warning)'
                : 'var(--primary)';
            const opacity = !visited
              ? 0.16
              : matchesFilter(item)
              ? 0.9
              : 0.22;
            return (
              <rect
                key={item.node.id}
                x={offsetX + item.x * scale}
                y={offsetY + item.y * scale}
                width={Math.max(6, item.w * scale)}
                height={Math.max(5, item.h * scale)}
                rx={2}
                fill={fill}
                fillOpacity={opacity}
                stroke={isActive ? 'var(--foreground)' : 'none'}
                strokeWidth={isActive ? 2 : 0}
              />
            );
          })}
          <rect
            x={vx}
            y={vy}
            width={vw}
            height={vh}
            rx={2}
            fill="var(--primary)"
            fillOpacity={0.14}
            stroke="var(--primary)"
            strokeWidth={1.5}
          />
        </svg>
      </div>
    </div>
  );
};
