/** Reads the room tags a LOGSPY 1.1.0+ device sends. Bad input never throws. */
export interface DeviceTags {
  tracking: boolean;
  /** Start time of the running recording (ms since the epoch). */
  recordingSince: number | null;
  userId: string;
  traits: Record<string, string>;
  actions: string[];
}

const MAX_ACTIONS = 20;

const parseJson = (raw: unknown): unknown => {
  if (typeof raw !== 'string') return null;
  try {
    return JSON.parse(raw);
  } catch (e) {
    return null;
  }
};

const text = (value: unknown) => (typeof value === 'string' ? value : '');

/** `null` for a device without the `tracking` tag: it gets no controls. */
export const parseDeviceTags = (
  tags?: Record<string, unknown> | null,
): DeviceTags | null => {
  if (!tags || (tags.tracking !== 'on' && tags.tracking !== 'off')) return null;

  const since = Number(text(tags.recording));
  const rawTraits = parseJson(tags.traits);
  const traits: Record<string, string> = {};
  if (rawTraits && typeof rawTraits === 'object' && !Array.isArray(rawTraits)) {
    Object.entries(rawTraits).forEach(([key, value]) => {
      if (typeof value === 'string') traits[key] = value;
    });
  }
  const rawActions = parseJson(tags.actions);
  const actions = Array.isArray(rawActions)
    ? Array.from(
        new Set(
          rawActions.filter(
            (a): a is string => typeof a === 'string' && a.trim() !== '',
          ),
        ),
      ).slice(0, MAX_ACTIONS)
    : [];

  return {
    tracking: tags.tracking === 'on',
    recordingSince: Number.isFinite(since) && since > 0 ? since : null,
    userId: text(tags.user),
    traits,
    actions,
  };
};

/** The name to show for the user, and the rest (id and other traits). */
export const describeUser = ({ userId, traits }: DeviceTags) => {
  const name = traits.name || userId;
  const details = [
    traits.name && userId ? userId : '',
    ...Object.entries(traits)
      .filter(([key]) => key !== 'name')
      .map(([key, value]) => `${key}: ${value}`),
  ].filter(Boolean);
  return { name, details: details.join(' · ') };
};

/**
 * Which app, project and user a room belongs to. Empty strings for what an old
 * device does not send.
 */
export const deviceIdentity = (tags?: Record<string, unknown> | null) => {
  // Also for a device without remote control, which has no `tracking` tag.
  const device = parseDeviceTags({ ...tags, tracking: 'off' })!;
  return {
    app: text(tags?.title),
    user: describeUser(device).name,
  };
};
