/** Pure chart maths: axis top, time ticks and sparkline points. */

/** A round axis top at or above `max`, with its grid values. */
export const niceScale = (max, lines = 4) => {
  const top = Math.max(Number(max) || 0, 1);
  const raw = top / lines;
  const power = 10 ** Math.floor(Math.log10(raw));
  const step = Math.max(1, [1, 2, 5, 10].find((n) => n * power >= raw) * power);
  const count = Math.ceil(top / step);
  return {
    max: step * count,
    ticks: Array.from({ length: count + 1 }, (_, i) => i * step),
  };
};

const MONTHS = 'Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec'.split(' ');
const two = (n) => String(n).padStart(2, '0');

export const dayLabel = (t) => {
  const date = new Date(t);
  return `${date.getDate()} ${MONTHS[date.getMonth()]}`;
};

export const hourLabel = (t) => {
  const date = new Date(t);
  return `${two(date.getHours())}:${two(date.getMinutes())}`;
};

/** What one bar covers, for the tooltip and the table. */
export const bucketLabel = (t, range) => {
  if (range === '30d') return dayLabel(t);
  if (range === '24h') return hourLabel(t);
  return `${dayLabel(t)}, ${hourLabel(t)}`;
};

/** Which buckets get a label under the axis, at most `max` of them. */
export const timeTicks = (times, range, max = 6) => {
  const step = Math.max(1, Math.ceil(times.length / max));
  if (range === '7d') {
    // One label where each new day starts.
    const days = times
      .map((t, index) => ({ index, label: dayLabel(t) }))
      .filter((tick, i, all) => i > 0 && tick.label !== all[i - 1].label);
    const every = Math.max(1, Math.ceil(days.length / max));
    return days.filter((_, i) => i % every === 0);
  }
  const label = range === '30d' ? dayLabel : hourLabel;
  return times
    .map((t, index) => ({ index, label: label(t) }))
    .filter((tick) => tick.index % step === 0);
};

/** SVG polyline points for a sparkline; a flat zero line sits at the bottom. */
export const sparkPoints = (values, width, height, pad = 1) => {
  if (!values?.length) return '';
  const max = Math.max(...values, 1);
  const stepX = values.length > 1 ? (width - pad * 2) / (values.length - 1) : 0;
  return values
    .map((v, i) => {
      const x = pad + i * stepX;
      const y = height - pad - (Math.max(v, 0) / max) * (height - pad * 2);
      return `${Number(x.toFixed(2))},${Number(y.toFixed(2))}`;
    })
    .join(' ');
};
