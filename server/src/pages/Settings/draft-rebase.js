/**
 * Puts a draft on top of settings published since it was started. Only what the
 * draft changed against its own baseline is carried over, so publishing it
 * does not undo what somebody else did.
 */
import {
  ALL_SETTING_KEYS,
  diffAllSettings,
  getFieldValue,
  normalizeProjectsMap,
  normalizeSettings,
  setFieldValue,
} from './settings-model.js';

/** Merged entry by entry. */
const MAPS = new Set([
  'privacy.urlLimits',
  'theme.colors',
  'strings.overrides',
  'strings.terms',
]);

/**
 * Merged by the items added and removed, with how two items are the same.
 * `ui.tabs` is not here: its order is the value.
 */
const LISTS = {
  'privacy.headers': (v) => v.toLowerCase(),
  'privacy.keys': (v) => v.toLowerCase(),
  'privacy.patterns': (v) => v,
  'capture.ignoreUrls': (v) => v,
  'ui.hiddenMenuItems': (v) => v,
};

const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);

/** Mine wins when both changed it; that is a conflict. */
function mergeValue(base, mine, theirs, name, conflicts) {
  if (same(mine, base)) return theirs;
  if (!same(theirs, base) && !same(theirs, mine)) conflicts.push(name);
  return mine;
}

function mergeMap(base, mine, theirs, name, conflicts) {
  const keys = new Set([...Object.keys(theirs), ...Object.keys(mine)]);
  Object.keys(base).forEach((key) => keys.add(key));
  const entries = [...keys].map((key) => [
    key,
    mergeValue(base[key], mine[key], theirs[key], `${name}.${key}`, conflicts),
  ]);
  return Object.fromEntries(entries.filter(([, value]) => value !== undefined));
}

function mergeList(base, mine, theirs, id) {
  const had = new Set(base.map(id));
  const kept = new Set(mine.map(id));
  const result = theirs.filter((v) => !had.has(id(v)) || kept.has(id(v)));
  const present = new Set(result.map(id));
  const added = mine.filter((v) => !had.has(id(v)) && !present.has(id(v)));
  return [...result, ...added];
}

function mergeSettings(base, mine, theirs, prefix, conflicts) {
  const [b, m, t] = [base, mine, theirs].map(normalizeSettings);
  return ALL_SETTING_KEYS.reduce((result, key) => {
    const values = [b, m, t].map((s) => getFieldValue(s, key));
    const name = `${prefix}${key}`;
    let value;
    if (MAPS.has(key)) value = mergeMap(...values, name, conflicts);
    else if (LISTS[key]) value = mergeList(...values, LISTS[key]);
    else value = mergeValue(...values, name, conflicts);
    return setFieldValue(result, key, value);
  }, t);
}

/** `undefined` when the project should not exist. */
function mergeProject(name, base, mine, theirs, conflicts) {
  if (mine && theirs) {
    return mergeSettings(base ?? {}, mine, theirs, `[${name}] `, conflicts);
  }
  // One side does not have it: added by one, or removed by one.
  const present = mine ?? theirs;
  if (!base || !present) return present;
  const edited = !same(normalizeSettings(present), normalizeSettings(base));
  if (edited) conflicts.push(`[${name}] (project override)`);
  // Mine counts: an override I edited stays, one I removed stays removed.
  return mine && edited ? mine : undefined;
}

/**
 * `baseline` and `mine` are the draft (`published`, `publishedProjects`,
 * `version`, `draft`, `projects`), `server` the settings published now.
 * Returns `{ settings, projects, notice }`; `notice` is `null` when nothing
 * was published in between or the draft changes nothing.
 */
export function carryDraft(pending, server) {
  const theirs = normalizeSettings(server.settings);
  const theirProjects = normalizeProjectsMap(server.projects);
  // Without a baseline there is no telling what the draft changed.
  if (!pending?.published) {
    return { settings: theirs, projects: theirProjects, notice: null };
  }
  const base = pending.publishedProjects || {};
  const mine = pending.projects || {};
  const conflicts = [];
  const settings = mergeSettings(
    pending.published,
    pending.draft,
    theirs,
    '',
    conflicts,
  );
  const names = new Set(
    [base, mine, theirProjects].flatMap((map) => Object.keys(map)),
  );
  const projects = Object.fromEntries(
    [...names]
      .map((name) => [
        name,
        mergeProject(
          name,
          base[name],
          mine[name],
          theirProjects[name],
          conflicts,
        ),
      ])
      .filter(([, value]) => value),
  );
  const moved =
    pending.version !== server.version ||
    diffAllSettings(pending.published, base, theirs, theirProjects).length > 0;
  const count = diffAllSettings(
    theirs,
    theirProjects,
    settings,
    projects,
  ).length;
  const notice =
    moved && (count || conflicts.length)
      ? { version: server.version, count, conflicts }
      : null;
  return { settings, projects, notice };
}
