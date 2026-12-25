/** A CSS mask that fades the edges a row can still be scrolled towards. */
export function edgeFadeMask(scrollLeft, clientWidth, scrollWidth, size = 24) {
  const left = scrollLeft > 1;
  const right = scrollLeft + clientWidth < scrollWidth - 1;
  if (!left && !right) return '';
  const start = left ? `transparent, black ${size}px` : 'black';
  const end = right ? `black calc(100% - ${size}px), transparent` : 'black';
  return `linear-gradient(to right, ${start}, ${end})`;
}
