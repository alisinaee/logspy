/** What a draft does not set is left out, so the device has nothing to refuse. */
const prune = (value) => {
  if (value === null || value === undefined || value === '') return undefined;
  if (Array.isArray(value)) return value.length ? value : undefined;
  if (typeof value !== 'object') return value;
  const entries = Object.entries(value)
    .map(([key, entry]) => [key, prune(entry)])
    .filter(([, entry]) => entry !== undefined);
  return entries.length ? Object.fromEntries(entries) : undefined;
};

/** The `/settings try` command for `draft`, or the one that ends a trial. */
export const tryCommand = (draft) => {
  if (!draft) return '/settings try off';
  const command = `/settings try ${JSON.stringify(prune(draft) ?? {})}`;
  // The device takes at most 32 KB.
  if (new TextEncoder().encode(command).length > 32 * 1024) {
    throw new Error('The draft is over 32 KB.');
  }
  return command;
};
