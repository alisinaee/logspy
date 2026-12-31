import { sparkPoints } from './chart-model';

/** A small trend line with subtle area fill. */
export const Sparkline = ({ values }: { values: number[] }) => {
  const pts = sparkPoints(values, 96, 24, 2);
  const area = pts ? `2,22 ${pts} 94,22` : '';
  return (
    <svg
      aria-hidden="true"
      width={96}
      height={24}
      viewBox="0 0 96 24"
      className="text-primary-text/85"
    >
      {area && <polygon points={area} fill="currentColor" fillOpacity={0.12} />}
      <polyline
        points={pts}
        fill="none"
        stroke="currentColor"
        strokeWidth={1.5}
        strokeLinejoin="round"
        strokeLinecap="round"
      />
    </svg>
  );
};
