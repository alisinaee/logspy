/**
 * Pure helpers for the on-device text overrides (`strings.overrides`).
 * `defaults` is the schema's `stringDefaults`: text name to English.
 */
import {
  MAX_STRING_OVERRIDES,
  MAX_STRING_OVERRIDE_LENGTH,
} from './settings-model.js';

const PLACEHOLDER_RE = /\{[A-Za-z]+\}/g;

/** `{name}` parts of the English text that `value` lacks. */
export function missingPlaceholders(english, value) {
  const wanted = new Set(String(english).match(PLACEHOLDER_RE) || []);
  return [...wanted].filter((part) => !value.includes(part));
}

/** Text names matching `query`, changed ones first, unknown ones before all. */
export function listTexts(defaults, overrides, query = '') {
  const needle = query.trim().toLowerCase();
  const matches = (key) =>
    !needle ||
    [key, defaults[key] || '', overrides[key] || ''].some((text) =>
      text.toLowerCase().includes(needle),
    );
  const rank = (key) => {
    if (!Object.hasOwn(defaults, key)) return 0;
    return Object.hasOwn(overrides, key) ? 1 : 2;
  };
  const keys = new Set([...Object.keys(overrides), ...Object.keys(defaults)]);
  return [...keys].filter(matches).sort((a, b) => rank(a) - rank(b));
}

/** Overrides with `key` set, or removed when `value` is empty. */
export function setText(overrides, key, value) {
  const next = { ...overrides };
  if (value === '') delete next[key];
  else next[key] = value;
  return next;
}

/** Every text with its current value, for a translator to edit. */
export function exportTexts(defaults, overrides) {
  return JSON.stringify({ ...defaults, ...overrides }, null, 2);
}

const readObject = (json) => {
  try {
    const value = JSON.parse(json);
    return value && typeof value === 'object' && !Array.isArray(value)
      ? value
      : null;
  } catch {
    return null;
  }
};

const textProblem = (defaults, key, value) => {
  if (!Object.hasOwn(defaults, key)) return 'unknown';
  if (typeof value !== 'string') return 'not text';
  if (value.length > MAX_STRING_OVERRIDE_LENGTH) return 'too long';
  return null;
};

/**
 * Applies a translator's JSON over `overrides`. A value equal to the English
 * one (or empty) removes the override. Returns `{ error }` or
 * `{ overrides, skipped }`; bad entries are skipped and listed.
 */
export function importTexts(defaults, overrides, json) {
  const file = readObject(json);
  if (!file) return { error: 'Not a JSON object of text names and values.' };
  let next = overrides;
  const skipped = [];
  for (const [key, value] of Object.entries(file)) {
    const problem = textProblem(defaults, key, value);
    if (problem) skipped.push(`${key} (${problem})`);
    else next = setText(next, key, value === defaults[key] ? '' : value);
  }
  if (Object.keys(next).length > MAX_STRING_OVERRIDES) {
    return { error: `More than ${MAX_STRING_OVERRIDES} texts would change.` };
  }
  return { overrides: next, skipped };
}
