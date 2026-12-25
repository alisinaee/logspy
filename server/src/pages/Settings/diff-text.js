/** One changed value, in the words of the panel. */
export function formatDiffValue(value) {
  if (value === null || value === undefined) return 'App default';
  if (typeof value === 'boolean') return value ? 'On' : 'Off';
  if (Array.isArray(value)) return value.length ? value.join(', ') : '(empty)';
  if (typeof value !== 'object') return String(value);
  return Object.keys(value).length ? JSON.stringify(value) : '(empty)';
}
