// Which flow-map nodes and edges are worth drawing. A long session has
// thousands of screens, and drawing all of them freezes the panel.

/** The part of the map that is on screen, in map units, plus a margin. */
export const visibleWorldRect = (pan, zoom, viewport, margin = 320) => {
  const z = zoom > 0 ? zoom : 1;
  return {
    left: -pan.x / z - margin,
    top: -pan.y / z - margin,
    right: (-pan.x + viewport.width) / z + margin,
    bottom: (-pan.y + viewport.height) / z + margin,
  };
};

const overlaps = (rect, x1, y1, x2, y2) =>
  x2 >= rect.left && x1 <= rect.right && y2 >= rect.top && y1 <= rect.bottom;

/** The nodes (x, y, w, h) that touch [rect]. Order is kept. */
export const cullItems = (items, rect) =>
  items.filter((item) => {
    const { x, y, w, h } = item;
    return overlaps(rect, x, y, x + w, y + h);
  });

/** The edges (x1, y1, x2, y2) whose box touches [rect]. Order is kept. */
export const cullEdges = (edges, rect) =>
  edges.filter((edge) =>
    overlaps(
      rect,
      Math.min(edge.x1, edge.x2),
      Math.min(edge.y1, edge.y2) - 28,
      Math.max(edge.x1, edge.x2),
      Math.max(edge.y1, edge.y2) + 28,
    ),
  );
