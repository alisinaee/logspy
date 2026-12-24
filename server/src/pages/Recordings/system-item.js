/** Finding the system details among the items of a recording file. */

export const isSystemItem = (item) => item?.type === 'system';

/**
 * A device sends its details again when they change, so the last ones count.
 *
 * @param {{data?: any}[]} items decoded system items, oldest first
 */
export function latestSystem(items) {
  for (let i = items.length - 1; i >= 0; i -= 1) {
    const data = items[i].data;
    if (data?.system || data?.features) return data;
  }
  return null;
}
