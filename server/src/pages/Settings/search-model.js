/** The sections of the settings page, the search over them and row texts. */

/** `id` is the `?tab=` value; `groups` are the schema groups it shows. */
export const SECTIONS = [
  { id: 'reports', label: 'Reports', groups: ['reports'] },
  { id: 'privacy', label: 'Privacy', groups: ['privacy'] },
  { id: 'capture', label: 'Capture', groups: ['capture'] },
  { id: 'tracking', label: 'Tracking', groups: ['tracking'] },
  { id: 'ui', label: 'Floating button & UI', groups: ['ui'] },
  { id: 'theme', label: 'Theme & texts', groups: ['theme', 'strings'] },
  { id: 'webhooks', label: 'Webhooks & alerts', groups: [] },
  { id: 'access', label: 'Tokens & audit', groups: [] },
  { id: 'devices', label: 'Devices & history', groups: [] },
];

/**
 * Keys of the fields whose label, key or description holds every word of the
 * query, or `null` when there is no query.
 */
export function searchSettings(fields, query) {
  const words = String(query || '')
    .toLowerCase()
    .split(/\s+/)
    .filter(Boolean);
  if (!words.length) return null;
  return new Set(
    fields
      .filter((field) => {
        const text =
          `${field.label} ${field.key} ${field.description}`.toLowerCase();
        return words.every((word) => text.includes(word));
      })
      .map((field) => field.key),
  );
}

/**
 * Splits a schema description into the sentence a row shows, the rest of the
 * explanation and the name in the app's code.
 */
export function splitDescription(description) {
  const [, text = '', inCode = ''] =
    /^([\s\S]*?)(?:\s*In code: ([\s\S]*?)\.?)?$/.exec(description || '') || [];
  const summary = /^[\s\S]*?[.!?](?=\s|$)/.exec(text)?.[0] ?? text;
  return { summary, rest: text.slice(summary.length).trim(), inCode };
}

/** How a project value and the Global one go together. */
export function scopeRule(key) {
  if (key.startsWith('privacy.') || key === 'capture.ignoreUrls') {
    return 'joined';
  }
  if (key === 'capture.storage' || key === 'tracking.remoteControl') {
    return 'stricter';
  }
  return 'replaces';
}
