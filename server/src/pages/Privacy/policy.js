/**
 * The privacy policy as the panel reads and edits it. Plain functions, so that
 * policy.selftest.mjs can run them.
 */

export const MAX_NAMES = 100;
export const MAX_NAME_LENGTH = 64;
export const MAX_BODY_BYTES = 2 * 1024 * 1024;

/** Patterns a device applies unless the app's developer turned them off. */
export const DEFAULT_PATTERNS = [
  'jwt',
  'auth_scheme',
  'named_value',
  'url_userinfo',
  'card',
];
export const OPTIONAL_PATTERNS = ['phone', 'iran_national_id'];
const ALL_PATTERNS = [...DEFAULT_PATTERNS, ...OPTIONAL_PATTERNS];

const isNameList = (value) =>
  Array.isArray(value) && value.every((item) => typeof item === 'string');

/**
 * The policy in a server answer. Throws for anything else, so that a wrong
 * answer is never shown as an empty policy.
 */
export function readPolicy(response) {
  const data = response?.data;
  const valid =
    response?.success === true &&
    Number.isInteger(data?.version) &&
    isNameList(data.headers) &&
    isNameList(data.keys) &&
    isNameList(data.patterns) &&
    (data.maxBodyBytes === null || Number.isInteger(data.maxBodyBytes)) &&
    typeof data.editable === 'boolean';
  if (!valid) throw new Error('The server did not send a privacy policy.');
  return data;
}

/**
 * What the form holds. The size stays text while it is typed.
 *
 * @param {I.PrivacyPolicy} policy
 */
export const toDraft = (policy) => ({
  headers: policy.headers,
  keys: policy.keys,
  patterns: policy.patterns,
  limitBody: policy.maxBodyBytes !== null,
  // 1024 is a power of two, so this turns back into the same bytes.
  bodyKb:
    policy.maxBodyBytes === null ? '' : String(policy.maxBodyBytes / 1024),
});

/** Bytes, `null` to leave it to the app, or `undefined` for a wrong size. */
export function bodyBytes({ limitBody, bodyKb }) {
  if (!limitBody) return null;
  const text = bodyKb.trim();
  if (!/^\d+(\.\d+)?$/.test(text)) return undefined;
  const bytes = Math.round(Number(text) * 1024);
  return bytes <= MAX_BODY_BYTES ? bytes : undefined;
}

export const isChanged = (draft, policy) => {
  const key = (value) =>
    JSON.stringify([
      value.headers,
      value.keys,
      ALL_PATTERNS.filter((id) => value.patterns.includes(id)),
      bodyBytes(value) === undefined ? value.bodyKb : bodyBytes(value),
    ]);
  return key(draft) !== key(toDraft(policy));
};

/**
 * @returns {'empty'|'long'|'chars'|'duplicate'|'full'|null} why the name cannot
 * be added to the list
 */
export function nameProblem(name, list) {
  if (!name) return 'empty';
  if (name.length > MAX_NAME_LENGTH) return 'long';
  if (!/^[A-Za-z0-9_.-]+$/.test(name)) return 'chars';
  const lower = name.toLowerCase();
  if (list.some((item) => item.toLowerCase() === lower)) return 'duplicate';
  if (list.length >= MAX_NAMES) return 'full';
  return null;
}

/**
 * Online devices by the rules they have. A device reports the version it uses
 * in the `privacy` tag; an SDK without rules has no such tag.
 *
 * @param {I.SpyRoom[]} rooms
 * @param {number} version
 */
export function groupDevices(rooms, version) {
  /** @type {Record<'current'|'older'|'unsupported', I.SpyRoom[]>} */
  const groups = { current: [], older: [], unsupported: [] };
  (rooms || []).forEach((room) => {
    if (!room.connections?.some((c) => c.userId === 'Client')) return;
    const tag = room.tags?.privacy;
    if (typeof tag !== 'string') groups.unsupported.push(room);
    else if (tag === String(version)) groups.current.push(room);
    else groups.older.push(room);
  });
  return groups;
}
