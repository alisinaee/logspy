/**
 * Time helpers that use the browser's own time zone. Every timestamp the
 * panel shows or exports goes through here, so the whole UI reads one clock.
 */

const partsFormat = new Intl.DateTimeFormat('en-US-u-nu-latn', {
  year: 'numeric',
  month: '2-digit',
  day: '2-digit',
  hour: '2-digit',
  minute: '2-digit',
  second: '2-digit',
  hourCycle: 'h23',
});

const zoneFormat = new Intl.DateTimeFormat('en-US', {
  timeZoneName: 'short',
});

const asDate = (value: unknown): Date | null => {
  const date =
    value instanceof Date ? value : new Date(value as string | number);
  return Number.isNaN(date.getTime()) ? null : date;
};

const read = (date: Date) => {
  const parts = partsFormat.formatToParts(date);
  const pick = (type: string) =>
    parts.find((item) => item.type === type)?.value ?? '';
  return {
    year: pick('year'),
    month: pick('month'),
    day: pick('day'),
    hour: pick('hour').padStart(2, '0'),
    minute: pick('minute').padStart(2, '0'),
    second: pick('second').padStart(2, '0'),
  };
};

/** Short name of the browser's time zone at that moment, such as "PST" or "GMT+3:30". */
export const zoneLabel = (value: unknown = new Date()): string => {
  const date = asDate(value) ?? new Date();
  return (
    zoneFormat.formatToParts(date).find((item) => item.type === 'timeZoneName')
      ?.value ?? ''
  );
};

/** Local date and time. Example: 2026-07-09 19:54:31 */
export const formatDateTime = (value: unknown): string => {
  const date = asDate(value);
  if (!date) return '';
  const part = read(date);
  return `${part.year}-${part.month}-${part.day} ${part.hour}:${part.minute}:${part.second}`;
};

/** Same clock, with the short zone name written out. */
export const formatAbsolute = (value: unknown): string => {
  const clock = formatDateTime(value);
  if (!clock) return '';
  const zone = zoneLabel(value);
  return zone ? `${clock} ${zone}` : clock;
};

/** Filename-safe local stamp. Example: 2026-07-09-19-54-31 */
export const formatStamp = (value: unknown): string => {
  const date = asDate(value);
  if (!date) return '';
  const part = read(date);
  return `${part.year}-${part.month}-${part.day}-${part.hour}-${part.minute}-${part.second}`;
};
