import { ReactNode, useCallback, useEffect, useRef } from 'react';
import { edgeFadeMask } from './edge-fade';

/** Scrolls sideways only, without a bar. A faded edge says there is more. */
export const ScrollRow = ({ children }: { children: ReactNode }) => {
  const ref = useRef<HTMLDivElement | null>(null);

  const fade = useCallback(() => {
    const el = ref.current;
    if (!el) return;
    const mask = edgeFadeMask(el.scrollLeft, el.clientWidth, el.scrollWidth);
    el.style.maskImage = mask;
    el.style.webkitMaskImage = mask;
  }, []);

  useEffect(() => {
    // The chosen tab may start outside the row.
    ref.current
      ?.querySelector('[aria-selected="true"], [aria-current="page"]')
      ?.scrollIntoView({ inline: 'nearest', block: 'nearest' });
    fade();
    window.addEventListener('resize', fade);
    return () => window.removeEventListener('resize', fade);
  }, [fade]);

  return (
    <div
      ref={ref}
      onScroll={fade}
      className="overflow-x-auto overflow-y-hidden overscroll-x-contain [scrollbar-width:none] [&::-webkit-scrollbar]:hidden"
    >
      {children}
    </div>
  );
};
