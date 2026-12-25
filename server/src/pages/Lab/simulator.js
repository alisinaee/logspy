/**
 * The Lab's engine. Every rule runs in Dart, the device's own code compiled to
 * `generated/lab-engine.js` by `dart run tool/gen_settings.dart`. This file only
 * calls it, so the web Lab, the CLI and MCP give the same answer.
 */
import engine from '../../generated/lab-engine.js';

const call = (name, ...args) => {
  const reply = JSON.parse(engine[name](...args));
  if (reply.error) throw new Error(reply.error);
  return reply.ok;
};

/** @type {Array<{ id: string; title: string; category: string; description: string }>} */
export const SCENARIOS = call('scenarios');

/** Only these settings change what a device sends. The look does not. */
const rulesOf = (settings) => ({
  privacy: settings?.privacy ?? {},
  capture: settings?.capture ?? {},
  tracking: { mode: settings?.tracking?.mode ?? null },
});

// A run takes up to half a second, so the same rules are not run twice.
const cache = new Map();
const CACHE_LIMIT = 64;

const run = (input, app) => {
  if (app) input.app = app;
  const key = JSON.stringify(input);
  let result = cache.get(key);
  if (!result) {
    const { draft, ...meta } = call('run', key).scenarios[0];
    result = { ...meta, ...draft };
    if (cache.size >= CACHE_LIMIT) cache.delete(cache.keys().next().value);
    cache.set(key, result);
  }
  return result;
};

/** `app` is the app's own limits, as `lab run --app` takes them. */
export const simulateScenario = (id, settings, app) =>
  run({ scenarios: [id], draft: rulesOf(settings) }, app);

export const simulateAll = (settings, app) =>
  SCENARIOS.map((s) => simulateScenario(s.id, settings, app));

/** Headers as JSON or as `Name: Value` lines. */
export const parseHeaders = (text) => {
  const raw = String(text ?? '').trim();
  if (!raw) return {};
  try {
    const json = JSON.parse(raw);
    if (json && typeof json === 'object' && !Array.isArray(json)) return json;
  } catch {
    // Not JSON: read lines.
  }
  return Object.fromEntries(
    raw
      .split('\n')
      .map((line) => [line, line.indexOf(':')])
      .filter(([, colon]) => colon > 0)
      .map(([line, colon]) => [
        line.slice(0, colon).trim(),
        line.slice(colon + 1).trim(),
      ]),
  );
};

/** The user's own data, as the engine takes it. It never leaves the browser. */
export const toCustomSample = (custom) => {
  const body = String(custom.body ?? '');
  const url = String(custom.url ?? '').trim();
  const secrets = String(custom.secrets ?? '')
    .split('\n')
    .map((value) => value.trim())
    .filter(Boolean);
  switch (custom.category) {
    case 'console':
      return { type: 'console', line: body, secrets };
    case 'error':
      return { type: 'error', message: body, secrets };
    case 'storage':
      return {
        type: 'storage',
        key: url || 'custom_key',
        value: body,
        secrets,
      };
    case 'route':
      return { type: 'route', path: url, secrets };
    default:
      return {
        type: 'request',
        method: custom.method || 'GET',
        url,
        headers: parseHeaders(custom.headers),
        body,
        secrets,
      };
  }
};

export const simulateCustomPayload = (custom, settings, app) =>
  run({ custom: toCustomSample(custom), draft: rulesOf(settings) }, app);

export const visibleSecrets = (result) =>
  result.secrets.filter((s) => s.status === 'visible');

/** Puts each draft result next to the published one and adds them up. */
export const compareSimulations = (draft, published) => {
  const items = draft.map((result) => {
    const other = published.find((p) => p.id === result.id) ?? null;
    return {
      id: result.id,
      title: result.title,
      changed: !!other && JSON.stringify(result) !== JSON.stringify(other),
      draft: result,
      published: other,
    };
  });
  const sum = (read) => draft.reduce((total, r) => total + read(r), 0);
  return {
    totalScenarios: draft.length,
    sent: sum((r) => r.sent),
    dropped: sum((r) => r.dropped),
    cut: sum((r) => r.cut),
    redactions: sum((r) => r.redactions),
    visible: sum((r) => visibleSecrets(r).length),
    bytesBefore: sum((r) => r.bytesBefore),
    bytesAfter: sum((r) => r.bytesAfter),
    changedCount: items.filter((i) => i.changed).length,
    items,
  };
};
