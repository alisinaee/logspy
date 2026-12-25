/**
 * Finds the field a refused save (400 INVALID_SETTINGS) is about. The server's
 * message starts with the key, or holds it after "unknown field" and the like.
 */
import { ALL_SETTING_KEYS } from './settings-model.js';

const TABS = {
  reports: 'reports',
  privacy: 'privacy',
  capture: 'capture',
  tracking: 'tracking',
  ui: 'ui',
  theme: 'theme',
  strings: 'theme',
};

const stripScope = (text, projects) => {
  // Longest name first: a project name may hold dots.
  const name = [...projects]
    .sort((a, b) => b.length - a.length)
    .find((item) => text.startsWith(`projects.${item}`));
  if (name === undefined) {
    return { project: '', rest: text.replace(/^settings\./, '') };
  }
  const rest = text.slice(`projects.${name}`.length).replace(/^[.:]\s*/, '');
  return { project: name, rest };
};

/**
 * Returns `{ project, key, tab }`, or null when the message names no field
 * that has a control.
 */
export function locateServerError(message, projects = []) {
  const text = String(message || '').replace(/^unknown field /, '');
  const { project, rest } = stripScope(text, projects);
  const key = ALL_SETTING_KEYS.filter(
    (item) =>
      rest.startsWith(item) && !/[A-Za-z0-9_]/.test(rest[item.length] || ''),
  ).sort((a, b) => b.length - a.length)[0];
  return key ? { project, key, tab: TABS[key.split('.')[0]] } : null;
}
