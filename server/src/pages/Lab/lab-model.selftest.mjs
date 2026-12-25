// The secrets card, the quick tweaks and the device helpers of the two pages.
import assert from 'node:assert/strict';
import { appLimitNote } from '../Settings/app-limit.js';
import {
  deviceLabel,
  readSettingsTag,
  tryBlocker,
} from '../Settings/devices-model.js';
import { formatDiffValue } from '../Settings/diff-text.js';
import { edgeFadeMask } from '../Settings/edge-fade.js';
import {
  createEmptySettings,
  groupDevicesBySettings,
  mergeProjectSettings,
} from '../Settings/settings-model.js';
import {
  NO_APP_LIMITS,
  appRuns,
  badNames,
  engineApp,
} from './app-limits-model.js';
import {
  addRules,
  collectVisible,
  findRule,
  removeRules,
} from './secrets-model.js';
import { simulateAll, simulateScenario } from './simulator.js';
import { effectiveAccent, toListItem, withAccent } from './tweaks-model.js';

// Devices
const room = (tags) => ({
  address: 'abcdef123',
  tags,
  connections: [{ userId: 'Client' }],
});
assert.equal(
  deviceLabel(room({ title: 'shop', traits: '{"name":"Sara"}', user: '7' })),
  'shop · Sara · abcd',
);
assert.equal(deviceLabel(room({ traits: 'bad' })), 'abcd');
assert.deepEqual(readSettingsTag('3+try'), { version: '3', trying: true });
assert.equal(tryBlocker(room({})), 'unsupported');
assert.equal(tryBlocker(room({ settings: '3' })), 'no-control');
assert.equal(tryBlocker(room({ settings: '3', tracking: 'off' })), '');
const groups = groupDevicesBySettings(
  [
    room({ settings: '3' }),
    room({ settings: '2' }),
    room({ settings: '2+try' }),
    room({}),
  ],
  3,
);
assert.deepEqual(
  Object.values(groups).map((list) => list.length),
  [1, 1, 1, 1],
);

// Small helpers
assert.equal(formatDiffValue(null), 'App default');
assert.equal(formatDiffValue([]), '(empty)');
assert.equal(edgeFadeMask(0, 300, 300), '');
assert.ok(
  edgeFadeMask(0, 300, 500).startsWith('linear-gradient(to right, black,'),
);
assert.ok(edgeFadeMask(200, 300, 500).includes('transparent, black 24px'));
const limited = (key) => appLimitNote({ key, security: 'app_limit_wins' });
assert.ok(limited('capture.print'));
assert.notEqual(limited('privacy.keys'), limited('capture.print'));
assert.equal(appLimitNote({ key: 'ui.title', security: 'panel_decides' }), '');

// Accent
const settings = createEmptySettings();
settings.theme.accent = '#111111';
settings.theme.colors = { accent: '#FF0000' };
assert.equal(effectiveAccent(settings.theme), '#FF0000');
const changed = withAccent(settings, settings, '#00FF00');
assert.equal(changed.theme.colors.accent, '#00FF00');
assert.equal(changed.theme.accent, '#111111');
assert.equal(withAccent(settings, settings, null).theme.accent, null);
const project = createEmptySettings();
const inProject = withAccent(
  project,
  mergeProjectSettings(settings, project),
  '#0000FF',
);
assert.equal(
  effectiveAccent(mergeProjectSettings(settings, inProject).theme),
  '#0000FF',
);
assert.deepEqual(toListItem(['a'], 'a', false), []);

// Secrets: each rule found really hides its secret, and undo takes it back.
const empty = createEmptySettings();
const visible = collectVisible(simulateAll(empty));
assert.ok(visible.length > 0);
const unsolved = [];
for (const secret of visible) {
  const run = (s) => simulateScenario(secret.scenario, s);
  const rules = findRule(run, empty, secret.id);
  if (!rules) {
    unsolved.push(`${secret.scenario}/${secret.id}`);
    continue;
  }
  const next = addRules(empty, rules);
  assert.notEqual(
    run(next).secrets.find((s) => s.id === secret.id).status,
    'visible',
  );
  assert.deepEqual(removeRules(next, rules).privacy, empty.privacy);
}
// No pattern knows an e-mail address inside a sentence.
assert.deepEqual(unsolved, ['log-flood/name']);

// The app's own limits
assert.equal(engineApp(NO_APP_LIMITS), null);
assert.deepEqual(engineApp({ off: ['print'], maxKB: '2' }), {
  print: false,
  maxBodyBytes: 2048,
});
assert.deepEqual(badNames('iban\nno spaces'), ['no spaces']);
const limits = { off: ['print'], maxKB: '', keys: 'iban', headers: '' };
const open = createEmptySettings();
open.capture.print = true;
const runs = appRuns(limits);
assert.ok(
  runs.scenario('console-talker', open).dropped >
    simulateScenario('console-talker', open).dropped,
);
const status = (result) => result.secrets.find((s) => s.id === 'iban').status;
assert.equal(status(simulateScenario('payment-pii', open)), 'visible');
assert.equal(status(runs.scenario('payment-pii', open)), 'hidden');

console.log('lab model selftest passed');
