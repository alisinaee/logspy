import { sparkPoints } from './chart-model';

/** A small trend line. The number beside it carries the value. */
export const Sparkline = ({ values }: { values: number[] }) => (
  <svg
    aria-hidden="true"
    width={96}
    height={24}
    viewBox="0 0 96 24"
    className="text-muted-foreground"
  >
    <polyline
      points={sparkPoints(values, 96, 24, 2)}
      fill="none"
      stroke="currentColor"
      strokeWidth={1.5}
      strokeLinejoin="round"
      strokeLinecap="round"
    />
  </svg>
);
