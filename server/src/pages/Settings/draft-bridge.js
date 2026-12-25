/**
 * Session-scoped bridge for carrying unsaved settings drafts between
 * `/settings` and `/lab` without touching server state.
 */
import { normalizeProjectsMap, normalizeSettings } from './settings-model.js';

const STORAGE_KEY = 'logspy:settings-lab-draft:v1';

function getStorage() {
  try {
    return typeof sessionStorage !== 'undefined' ? sessionStorage : null;
  } catch {
    return null;
  }
}

/**
 * Saves the active draft and published baseline for Lab testing.
 */
export function saveLabDraft(payload) {
  const storage = getStorage();
  if (!storage || !payload) return false;
  try {
    const serialized = JSON.stringify({
      draft: normalizeSettings(payload.draft),
      published: payload.published
        ? normalizeSettings(payload.published)
        : null,
      project: typeof payload.project === 'string' ? payload.project : '',
      projects: payload.projects ? normalizeProjectsMap(payload.projects) : {},
      publishedProjects: payload.publishedProjects
        ? normalizeProjectsMap(payload.publishedProjects)
        : {},
      version: Number.isInteger(payload.version) ? payload.version : 0,
      editable: Boolean(payload.editable),
      note: typeof payload.note === 'string' ? payload.note : '',
      source: typeof payload.source === 'string' ? payload.source : 'settings',
      savedAt: new Date().toISOString(),
    });
    storage.setItem(STORAGE_KEY, serialized);
    return true;
  } catch {
    return false;
  }
}

/**
 * Loads the pending draft from sessionStorage, or null if none exists.
 */
export function loadLabDraft() {
  const storage = getStorage();
  if (!storage) return null;
  try {
    const raw = storage.getItem(STORAGE_KEY);
    if (!raw) return null;
    const parsed = JSON.parse(raw);
    if (!parsed || typeof parsed !== 'object' || !parsed.draft) return null;
    return {
      draft: normalizeSettings(parsed.draft),
      published: parsed.published ? normalizeSettings(parsed.published) : null,
      project: typeof parsed.project === 'string' ? parsed.project : '',
      projects: normalizeProjectsMap(parsed.projects),
      publishedProjects: normalizeProjectsMap(parsed.publishedProjects),
      version: Number.isInteger(parsed.version) ? parsed.version : 0,
      editable: Boolean(parsed.editable),
      note: typeof parsed.note === 'string' ? parsed.note : '',
      source: typeof parsed.source === 'string' ? parsed.source : 'settings',
      savedAt: typeof parsed.savedAt === 'string' ? parsed.savedAt : '',
    };
  } catch {
    return null;
  }
}

/** Removes any stored Lab draft. */
export function clearLabDraft() {
  const storage = getStorage();
  if (!storage) return;
  try {
    storage.removeItem(STORAGE_KEY);
  } catch {
    /* ignore */
  }
}
