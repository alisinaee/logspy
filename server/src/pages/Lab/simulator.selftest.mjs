// The compiled engine must give what the Dart code gives: the shared vectors
// of every LOGSPY SDK, and the results kept by
// packages/logspy_mcp/test/lab_engine_test.dart.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import engine from '../../generated/lab-engine.js';
import { createEmptySettings } from '../Settings/settings-model.js';
import {
  SCENARIOS,
  compareSimulations,
  simulateAll,
  simulateCustomPayload,
  simulateScenario,
} from './simulator.js';
import { tryCommand } from './try-command.js';

const read = (path) =>
  JSON.parse(
    readFileSync(new URL(`../../../../packages/${path}`, import.meta.url)),
  );

const call = (name, input) => {
  const reply = JSON.parse(engine[name](input));
  assert.equal(reply.error, undefined, reply.error);
  return reply.ok;
};

for (const vector of read('logspy/test/format/vectors.json')) {
  const run = (text) =>
    call(
      'applyPatterns',
      JSON.stringify({ text, enable: vector.enable ?? [] }),
    );
  const out = run(vector.in);
  assert.equal(out, vector.out, vector.in);
  assert.equal(run(out), out, vector.in);
}

for (const vector of read('logspy/test/format/vectors_parts.json')) {
  if (vector.web === true) continue;
  assert.deepEqual(
    call('hideParts', JSON.stringify(vector.in)),
    vector.out,
    JSON.stringify(vector.in),
  );
}

for (const { name, input, result } of read('logspy_mcp/test/lab_golden.json')) {
  assert.deepEqual(call('run', JSON.stringify(input)), result, name);
}

// The adapter the pages use.
const settings = createEmptySettings();
const all = simulateAll(settings);
assert.equal(SCENARIOS.length, 13);
assert.equal(all.length, SCENARIOS.length);
assert.equal(compareSimulations(all, all).changedCount, 0);

const noPrint = createEmptySettings();
noPrint.capture.print = false;
const compared = compareSimulations(
  [simulateScenario('console-talker', noPrint)],
  [simulateScenario('console-talker', settings)],
);
assert.equal(compared.changedCount, 1);
assert.equal(compared.dropped, 2);

const own = simulateCustomPayload(
  {
    category: 'network',
    method: 'POST',
    url: 'https://api.shop.test/pay?token=abc99',
    headers: 'X-Mine: hidden-me',
    body: '{"note":"seen-me"}',
    secrets: 'abc99\nhidden-me\nseen-me',
  },
  { ...settings, privacy: { ...settings.privacy, headers: ['x-mine'] } },
);
assert.deepEqual(
  own.secrets.map((s) => s.status),
  ['hidden', 'hidden', 'visible'],
);

assert.equal(tryCommand(null), '/settings try off');
assert.equal(
  tryCommand({ ...settings, capture: { ...settings.capture, print: false } })
    .split(' ')
    .slice(0, 2)
    .join(' '),
  '/settings try',
);
assert.ok(!tryCommand(settings).includes('null'));

console.log('lab engine selftest passed');
