/**
 * What the app's own code sets. The Lab runs with it, so a result follows
 * "app limit wins".
 */
import { nameProblem } from '../Settings/settings-model.js';
import { addRules } from './secrets-model.js';
import {
  simulateAll,
  simulateCustomPayload,
  simulateScenario,
} from './simulator.js';

export const APP_SWITCHES = [
  'print',
  'debugPrint',
  'errors',
  'network',
  'ioHttpClient',
  'routes',
  'storage',
];

export const NO_APP_LIMITS = { off: [], maxKB: '', keys: '', headers: '' };

const lines = (text) =>
  String(text)
    .split('\n')
    .map((line) => line.trim())
    .filter(Boolean);

/** Names typed one per line that the panel's rules do not accept. */
export const badNames = (text) =>
  lines(text).filter((name) => nameProblem(name) !== null);

/** The engine's `app` input, or `null` when the app sets nothing. */
export function engineApp({ off, maxKB }) {
  const app = Object.fromEntries(off.map((name) => [name, false]));
  if (maxKB !== '' && Number(maxKB) >= 0) {
    app.maxBodyBytes = Math.round(Number(maxKB) * 1024);
  }
  return Object.keys(app).length ? app : null;
}

/**
 * The device joins the app's names with the server's, so the extra names are
 * added to the settings the run gets.
 */
export function withAppNames(settings, limits) {
  const rules = ['headers', 'keys'].flatMap((list) =>
    lines(limits[list])
      .filter((name) => nameProblem(name) === null)
      .map((name) => ({ list, name })),
  );
  return rules.length ? addRules(settings, rules) : settings;
}

/** The Lab's runs under these app limits. */
export function appRuns(limits) {
  const app = engineApp(limits);
  return {
    scenario: (id, settings) =>
      simulateScenario(id, withAppNames(settings, limits), app),
    all: (settings) => simulateAll(withAppNames(settings, limits), app),
    custom: (custom, settings) =>
      simulateCustomPayload(custom, withAppNames(settings, limits), app),
  };
}
