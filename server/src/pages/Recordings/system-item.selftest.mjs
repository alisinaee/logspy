import { isSystemItem, latestSystem } from './system-item.js';

const assert = (cond, message) => {
  if (!cond) throw new Error(message);
};

assert(isSystemItem({ type: 'system' }), 'system item');
assert(!isSystemItem({ type: 'console' }), 'console item');
assert(!isSystemItem(null), 'broken item');

const older = { system: { ua: 'old' } };
const newer = { system: { ua: 'new' } };
assert(latestSystem([{ data: older }, { data: newer }]) === newer, 'latest');
// An item that could not be read does not hide the one before it.
assert(latestSystem([{ data: older }, { data: null }]) === older, 'broken');
assert(latestSystem([]) === null, 'old recording without details');

console.log('system-item selftest passed');
