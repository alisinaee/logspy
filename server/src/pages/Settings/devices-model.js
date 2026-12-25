/** How a connected device is named, and whether it can try a draft. */

const TRY_SUFFIX = '+try';
const MAX_APP = 40;

const text = (value) => (typeof value === 'string' ? value.trim() : '');

const parseTraits = (raw) => {
  try {
    return JSON.parse(text(raw)) || {};
  } catch {
    return {};
  }
};

export const isClient = (room) =>
  Boolean(room?.connections?.some((c) => c.userId === 'Client'));

/** `title · user · id`, so the same device reads the same everywhere. */
export function deviceLabel(room) {
  const tags = room?.tags || {};
  const app = (text(tags.title) || text(room?.name)).slice(0, MAX_APP);
  const user = text(parseTraits(tags.traits).name) || text(tags.user);
  return [app, user, String(room?.address || '').slice(0, 4)]
    .filter(Boolean)
    .join(' · ');
}

/** The `settings` tag: the version a device holds and whether it tries a draft. */
export function readSettingsTag(raw) {
  let value = String(raw ?? '').trim();
  const trying = value.endsWith(TRY_SUFFIX);
  if (trying) value = value.slice(0, -TRY_SUFFIX.length);
  if (value.startsWith('{')) value = String(parseTraits(value).version ?? '');
  return { version: value, trying };
}

/**
 * Why a draft cannot be tried on `room`: `unsupported` (no `settings` tag),
 * `no-control` (no `tracking` tag: remote control is off), or `''`.
 */
export function tryBlocker(room) {
  if (!readSettingsTag(room?.tags?.settings).version) return 'unsupported';
  const tracking = room.tags.tracking;
  return tracking === 'on' || tracking === 'off' ? '' : 'no-control';
}
