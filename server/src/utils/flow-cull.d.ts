export interface WorldRect {
  left: number;
  top: number;
  right: number;
  bottom: number;
}

export function visibleWorldRect(
  pan: { x: number; y: number },
  zoom: number,
  viewport: { width: number; height: number },
  margin?: number,
): WorldRect;

export function cullItems<T extends { x: number; y: number; w: number; h: number }>(
  items: T[],
  rect: WorldRect,
): T[];

export function cullEdges<
  T extends { x1: number; y1: number; x2: number; y2: number },
>(edges: T[], rect: WorldRect): T[];
