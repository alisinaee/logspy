import assert from 'node:assert/strict';
import {
  bodyBytes,
  groupDevices,
  isChanged,
  nameProblem,
  readPolicy,
  toDraft,
} from './policy.js';

const policy = {
  version: 3,
  headers: ['x-foo'],
  keys: ['iban'],
  patterns: ['phone'],
  maxBodyBytes: 500000,
  editable: true,
};

assert.equal(readPolicy({ success: true, data: policy }), policy);
// A failed or foreign answer is an error, never an empty policy.
for (const answer of [
  undefined,
  '<!doctype html>',
  { success: false, data: null },
  { success: true, data: true },
  { success: true, data: { ...policy, headers: null } },
]) {
  assert.throws(() => readPolicy(answer));
}

const draft = toDraft(policy);
assert.equal(bodyBytes(draft), 500000);
assert.equal(isChanged(draft, policy), false);
assert.equal(isChanged({ ...draft, keys: [] }, policy), true);
assert.equal(isChanged({ ...draft, limitBody: false }, policy), true);
assert.equal(isChanged({ ...draft, bodyKb: 'x' }, policy), true);

const size = (bodyKb) => bodyBytes({ limitBody: true, bodyKb });
assert.equal(size('0'), 0);
assert.equal(size('2048'), 2097152);
for (const bad of ['', '2049', '-1', '1e3', 'abc']) {
  assert.equal(size(bad), undefined, bad);
}

assert.equal(nameProblem('X-Token.v_2', []), null);
assert.equal(nameProblem('', []), 'empty');
assert.equal(nameProblem('a b', []), 'chars');
assert.equal(nameProblem('a'.repeat(65), []), 'long');
assert.equal(nameProblem('IBAN', ['iban']), 'duplicate');
assert.equal(
  nameProblem(
    'new',
    Array.from({ length: 100 }, (_, i) => `n${i}`),
  ),
  'full',
);

const room = (address, tags, userId = 'Client') => ({
  address,
  tags,
  connections: [{ userId }],
});
const groups = groupDevices(
  [
    room('a', { privacy: '3' }),
    room('b', { privacy: '2' }),
    room('c', {}),
    room('d', { privacy: '3' }, 'Debugger'),
  ],
  3,
);
assert.deepEqual(
  Object.values(groups).map((list) => list.map((r) => r.address)),
  [['a'], ['b'], ['c']],
);

console.log('privacy policy: ok');
