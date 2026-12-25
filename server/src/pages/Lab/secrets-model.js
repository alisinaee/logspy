/**
 * The secrets a draft still sends, and the rule that hides one. Every answer is
 * checked on the engine: a rule is only offered when it does hide the secret.
 */
import { nameProblem } from '../Settings/settings-model.js';

const PATTERNS = ['phone', 'iran_national_id'];
const LISTS = ['patterns', 'headers', 'keys'];

/** Hiding these changes how a body is read, so it hides far too much. */
const STRUCTURE = new Set(['content-type', 'content-length', 'accept']);

/** Where a name of a value can stand in what a device sends. */
const NAMES = [
  ['headers', /^([A-Za-z0-9_-]+): /gm],
  ['keys', /\\?"([A-Za-z0-9_.-]+)\\?"\s*:\s*(?=\\?"|-?\d)/g],
  ['keys', /([A-Za-z_][A-Za-z0-9_.-]*)=/g],
  ['keys', /([A-Za-z_][A-Za-z0-9_-]*):[ \t]+(?=[^\s{[])/g],
];

export const visibleIn = (result) =>
  result.secrets
    .filter((s) => s.status === 'visible')
    .map((s) => ({
      scenario: result.id,
      title: result.title,
      id: s.id,
      label: s.label,
    }));

/** `results` are scenario results of one side (draft or published). */
export const collectVisible = (results) => results.flatMap(visibleIn);

/** Every rule that could hide something of `result` and is not in `privacy`. */
export function candidateRules(result, privacy) {
  const text = result.items
    .flatMap((item) => [item.title, item.sent, item.raw])
    .join('\n');
  const found = PATTERNS.map((name) => ({ list: 'patterns', name }));
  for (const [list, pattern] of NAMES) {
    for (const match of text.matchAll(pattern)) {
      found.push({ list, name: match[1] });
    }
  }
  const seen = new Set();
  return found.filter(({ list, name }) => {
    if (STRUCTURE.has(name.toLowerCase())) return false;
    const id = `${list}:${name.toLowerCase()}`;
    if (seen.has(id)) return false;
    seen.add(id);
    const has = privacy[list].some(
      (v) => v.toLowerCase() === name.toLowerCase(),
    );
    return !has && (list === 'patterns' || nameProblem(name) === null);
  });
}

export function addRules(settings, rules) {
  const privacy = { ...settings.privacy };
  for (const list of LISTS) {
    const names = rules.filter((r) => r.list === list).map((r) => r.name);
    privacy[list] = Array.from(new Set([...privacy[list], ...names]));
  }
  return { ...settings, privacy };
}

export function removeRules(settings, rules) {
  const privacy = { ...settings.privacy };
  for (const list of LISTS) {
    const names = new Set(
      rules.filter((r) => r.list === list).map((r) => r.name),
    );
    privacy[list] = privacy[list].filter((name) => !names.has(name));
  }
  return { ...settings, privacy };
}

/**
 * The one rule that hides `secretId`, found by halving the candidates, so the
 * engine runs only a few times. `run(settings)` gives the scenario's result.
 * Returns `null` when no rule hides it.
 */
export function findRule(run, settings, secretId) {
  const hides = (rules) =>
    rules.length > 0 &&
    run(addRules(settings, rules)).secrets.some(
      (s) => s.id === secretId && s.status !== 'visible',
    );
  let rules = candidateRules(run(settings), settings.privacy);
  if (!hides(rules)) return null;
  while (rules.length > 1) {
    const half = Math.ceil(rules.length / 2);
    const first = rules.slice(0, half);
    const second = rules.slice(half);
    if (hides(first)) rules = first;
    else if (hides(second)) rules = second;
    // Only both together hide it.
    else return rules.length > 4 ? null : rules;
  }
  return rules;
}
