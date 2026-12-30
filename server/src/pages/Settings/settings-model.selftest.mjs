import assert from 'node:assert/strict';
import {
  ALL_PATTERNS,
  DEFAULT_PATTERNS,
  EMPTY_SETTINGS,
  HIDDEN_MENU_ITEMS,
  OPTIONAL_PATTERNS,
  VIEWER_TABS,
  cloneSettings,
  createEmptySettings,
  diffAllSettings,
  diffSettings,
  formatBytesShort,
  getFieldValue,
  groupDevicesBySettings,
  isValidTimeZone,
  mergeProjectSettings,
  nameProblem,
  normalizeProjectsMap,
  normalizeSettings,
  projectNameProblem,
  readHistoryResponse,
  readSettingsResponse,
  setFieldValue,
  settingsToCliCommand,
  validateSettings,
} from './settings-model.js';
import { clearLabDraft, loadLabDraft, saveLabDraft } from './draft-bridge.js';

// 1. Normalization & cloning
const empty = createEmptySettings();
assert.deepEqual(empty, EMPTY_SETTINGS);
const partial = normalizeSettings({
  privacy: { headers: ['x-a', 42], maxBodyBytes: 1024, extra: true },
  capture: { print: false, debugPrint: 'yes' },
  ui: { title: '', button: { size: 48, label: 'QA' }, tabs: ['network'] },
  theme: { accent: '#2563EB', radius: 12 },
  strings: { textDirection: 'rtl', overrides: { viewLogs: 'Open', bad: 9 } },
});
assert.deepEqual(partial.privacy.headers, ['x-a']);
assert.equal(partial.privacy.maxBodyBytes, 1024);
assert.equal(partial.capture.print, false);
assert.equal(partial.capture.debugPrint, null);
assert.equal(partial.ui.title, null);
assert.equal(partial.ui.button.size, 48);
assert.deepEqual(partial.ui.tabs, ['network']);
assert.deepEqual(partial.strings.overrides, { viewLogs: 'Open' });

const cloned = cloneSettings(partial);
cloned.privacy.headers.push('x-b');
assert.deepEqual(partial.privacy.headers, ['x-a']);

const projMap = normalizeProjectsMap({ shop: { theme: { preset: 'light' } } });
assert.equal(projMap.shop.theme.preset, 'light');
assert.equal(projMap.shop.capture.print, null);

// 2. Response readers
const validResponse = {
  success: true,
  data: {
    schemaVersion: 1,
    version: 4,
    updatedAt: '2026-01-01T00:00:00Z',
    note: 'release',
    editable: true,
    settings: partial,
    projects: { shop: { privacy: { keys: ['iban'] } } },
    project: 'shop',
  },
};
const parsed = readSettingsResponse(validResponse);
assert.equal(parsed.version, 4);
assert.equal(parsed.project, 'shop');
assert.deepEqual(parsed.projects.shop.privacy.keys, ['iban']);

for (const bad of [
  undefined,
  { success: false, data: validResponse.data },
  { success: true, data: { ...validResponse.data, version: -1 } },
  { success: true, data: { ...validResponse.data, editable: 'yes' } },
  { success: true, data: { ...validResponse.data, settings: null } },
]) {
  assert.throws(() => readSettingsResponse(bad));
}

const hist = readHistoryResponse({
  success: true,
  data: [
    {
      version: 2,
      updatedAt: '2026-01-02T00:00:00Z',
      note: 'n',
      settings: { privacy: { keys: ['iban'] } },
      changedKeys: ['privacy.keys'],
      summary: 'Added iban',
    },
  ],
});
assert.equal(hist.length, 1);
assert.equal(hist[0].savedAt, '2026-01-02T00:00:00Z');
assert.equal(hist[0].summary, 'Added iban');
assert.equal(
  readHistoryResponse({
    success: true,
    data: { entries: [{ version: 1, settings: {} }] },
  }).length,
  1,
);
assert.throws(() => readHistoryResponse({ success: false, data: [] }));
assert.throws(() => readHistoryResponse({ success: true, data: {} }));

// 3. Name, project name & timezone validation
assert.equal(nameProblem('X-Tenant.v_1', []), null);
assert.equal(nameProblem('', []), 'empty');
assert.equal(nameProblem('---', []), 'chars');
assert.equal(nameProblem('a b', []), 'chars');
assert.equal(nameProblem('x'.repeat(65), []), 'long');
assert.equal(nameProblem('X-Token', ['x-token']), 'duplicate');
assert.equal(
  nameProblem(
    'new',
    Array.from({ length: 100 }, (_, i) => `k${i}`),
  ),
  'full',
);

assert.equal(projectNameProblem('mobile-app.v1', []), null);
assert.equal(projectNameProblem('', []), 'empty');
assert.equal(projectNameProblem('bad space', []), 'chars');
assert.equal(projectNameProblem('dup', ['dup']), 'duplicate');

assert.equal(isValidTimeZone(null), true);
assert.equal(isValidTimeZone('local'), true);
assert.equal(isValidTimeZone('UTC'), true);
assert.equal(isValidTimeZone('UTC+03:30'), true);
assert.equal(isValidTimeZone('UTC-05:00'), true);
assert.equal(isValidTimeZone('UTC+14:00'), true);
assert.equal(isValidTimeZone('UTC+14:30'), false);
assert.equal(isValidTimeZone('UTC+15:00'), false);
assert.equal(isValidTimeZone('UTC+03:60'), false);
assert.equal(isValidTimeZone('America/New_York'), false);

// 4. Full settings validation
assert.equal(validateSettings(createEmptySettings()).valid, true);
assert.equal(
  validateSettings(partial, { shop: { ui: { title: 'Shop' } } }).valid,
  true,
);

const badSettings = createEmptySettings();
badSettings.privacy.headers = ['x-a', 'X-A'];
badSettings.privacy.patterns = ['unknown'];
badSettings.privacy.maxBodyBytes = 3 * 1024 * 1024;
badSettings.privacy.bodyPreviewBytes = -1;
badSettings.privacy.urlLimits = { '': 100 };
badSettings.capture.ignoreUrls = ['   '];
badSettings.tracking.mode = 'never';
badSettings.tracking.timeZone = 'Mars/Olympus';
badSettings.ui.title = 't'.repeat(49);
badSettings.ui.button.label = 'TOOLONG';
badSettings.ui.button.size = 20;
badSettings.ui.button.idleOpacity = 1.5;
badSettings.ui.button.alignment = 'center';
badSettings.ui.tabs = ['console', 'console'];
badSettings.ui.hiddenMenuItems = ['bogus'];
badSettings.theme.preset = 'neon';
badSettings.theme.accent = 'blue';
badSettings.theme.radius = 30;
badSettings.theme.fontFamily = 'f'.repeat(65);
badSettings.theme.monoFontFamily = 'm'.repeat(65);
badSettings.strings.textDirection = 'up';
badSettings.strings.overrides = { '': 'x' };
badSettings.strings.terms = { page: 'x'.repeat(81) };

const validation = validateSettings(badSettings, { 'bad name!': {} });
assert.equal(validation.valid, false);
for (const expectedKey of [
  'privacy.headers',
  'privacy.patterns',
  'privacy.maxBodyBytes',
  'privacy.bodyPreviewBytes',
  'privacy.urlLimits',
  'capture.ignoreUrls',
  'tracking.mode',
  'tracking.timeZone',
  'ui.title',
  'ui.button.label',
  'ui.button.size',
  'ui.button.idleOpacity',
  'ui.button.alignment',
  'ui.tabs',
  'ui.hiddenMenuItems',
  'theme.preset',
  'theme.accent',
  'theme.radius',
  'theme.fontFamily',
  'theme.monoFontFamily',
  'strings.textDirection',
  'strings.overrides',
  'strings.terms',
  'projects.bad name!',
]) {
  assert.ok(validation.errors[expectedKey], `missing error for ${expectedKey}`);
}

// 5. Project merge (strictest wins vs override wins)
const globalCfg = normalizeSettings({
  privacy: {
    headers: ['x-global'],
    keys: ['ssn'],
    patterns: ['jwt', 'phone'],
    maxBodyBytes: 100000,
    bodyPreviewBytes: 50000,
    urlLimits: { '/export': 60000, '/global': 20000 },
  },
  capture: {
    print: true,
    storage: false,
    ignoreUrls: ['/health'],
  },
  tracking: {
    mode: 'always',
    remoteControl: false,
    timeZone: 'UTC',
  },
  ui: {
    title: 'Global',
    button: { label: 'LS', size: 52 },
    tabs: ['console', 'network'],
    hiddenMenuItems: ['debugLink'],
  },
  theme: { preset: 'dark', accent: '#111111' },
  strings: {
    textDirection: 'ltr',
    overrides: { search: 'Find', clear: 'Reset' },
    terms: { page: 'Page' },
  },
});

const overrideCfg = normalizeSettings({
  privacy: {
    headers: ['X-Global', 'x-project'],
    keys: ['iban'],
    patterns: ['iran_national_id'],
    maxBodyBytes: 500000, // larger than global -> global wins!
    bodyPreviewBytes: 10000, // smaller than global -> override wins!
    urlLimits: { '/export': 80000, '/pay': 5000 },
  },
  capture: {
    print: false, // override wins
    storage: true, // strictest wins -> stays false!
    ignoreUrls: ['/metrics'],
  },
  tracking: {
    mode: 'on-demand', // override wins
    remoteControl: true, // respect app off -> stays false!
    timeZone: 'UTC+03:30',
  },
  ui: {
    title: 'Checkout',
    button: { label: 'QA', size: 44 },
    tabs: ['errors', 'network'],
    hiddenMenuItems: ['upload'],
  },
  theme: { preset: 'light', accent: '#2563EB' },
  strings: {
    textDirection: 'rtl',
    overrides: { search: 'جستجو' },
    terms: { push: 'ورود' },
  },
});

const merged = mergeProjectSettings(globalCfg, overrideCfg);
assert.deepEqual(merged.privacy.headers, ['x-global', 'x-project']);
assert.deepEqual(merged.privacy.keys, ['ssn', 'iban']);
assert.deepEqual(merged.privacy.patterns, ['jwt', 'phone', 'iran_national_id']);
assert.equal(merged.privacy.maxBodyBytes, 100000);
assert.equal(merged.privacy.bodyPreviewBytes, 10000);
assert.deepEqual(merged.privacy.urlLimits, {
  '/export': 60000,
  '/global': 20000,
  '/pay': 5000,
});
assert.equal(merged.capture.print, false);
assert.equal(merged.capture.storage, false);
assert.deepEqual(merged.capture.ignoreUrls, ['/health', '/metrics']);
assert.equal(merged.tracking.mode, 'on-demand');
assert.equal(merged.tracking.remoteControl, false);
assert.equal(merged.tracking.timeZone, 'UTC+03:30');
assert.equal(merged.ui.title, 'Checkout');
assert.equal(merged.ui.button.label, 'QA');
assert.equal(merged.ui.button.size, 44);
assert.deepEqual(merged.ui.tabs, ['errors', 'network']);
assert.deepEqual(merged.ui.hiddenMenuItems, ['upload']);
assert.equal(merged.theme.preset, 'light');
assert.equal(merged.theme.accent, '#2563EB');
assert.equal(merged.strings.textDirection, 'rtl');
assert.deepEqual(merged.strings.overrides, { search: 'جستجو', clear: 'Reset' });
assert.deepEqual(merged.strings.terms, { page: 'Page', push: 'ورود' });

// Verify reverse direction: global null/true, override false
const merged2 = mergeProjectSettings(
  normalizeSettings({
    capture: { storage: true },
    tracking: { remoteControl: true },
  }),
  normalizeSettings({
    capture: { storage: false },
    tracking: { remoteControl: false },
  }),
);
assert.equal(merged2.capture.storage, false);
assert.equal(merged2.tracking.remoteControl, false);

// 6. Field helpers & diffing
const updated = setFieldValue(empty, 'ui.button.size', 60);
assert.equal(getFieldValue(updated, 'ui.button.size'), 60);
assert.equal(getFieldValue(empty, 'ui.button.size'), null);

const p1 = setFieldValue(empty, 'privacy.patterns', ['phone', 'jwt']);
const p2 = setFieldValue(empty, 'privacy.patterns', ['jwt', 'phone']);
assert.equal(diffSettings(p1, p2).length, 0);

const m1 = setFieldValue(empty, 'ui.hiddenMenuItems', ['upload', 'tracking']);
const m2 = setFieldValue(empty, 'ui.hiddenMenuItems', ['tracking', 'upload']);
assert.equal(diffSettings(m1, m2).length, 0);

const allDiff = diffAllSettings(empty, { oldProj: empty }, updated, {
  newProj: setFieldValue(empty, 'theme.preset', 'light'),
  emptyProj: empty,
});
assert.ok(allDiff.some((c) => c.key === 'ui.button.size' && c.after === 60));
assert.ok(
  allDiff.some(
    (c) => c.key === '[oldProj] (project override)' && c.after === 'removed',
  ),
);
assert.ok(
  allDiff.some(
    (c) => c.key === '[newProj] theme.preset' && c.after === 'light',
  ),
);
assert.ok(
  allDiff.some(
    (c) => c.key === '[emptyProj] (project override)' && c.after === 'added',
  ),
);

// 7. CLI command generation
assert.equal(settingsToCliCommand(empty), 'logspy settings get');
assert.equal(
  settingsToCliCommand(empty, 'shop'),
  'logspy settings get --project shop',
);
const cli = settingsToCliCommand(
  normalizeSettings({
    privacy: {
      headers: ['x-a', 'x-b'],
      patterns: ['jwt', 'phone'],
      urlLimits: { '/pay': 0 },
    },
    ui: { title: 'QA Inspector' },
  }),
  'shop',
);
assert.match(cli, /^logspy settings set --project shop /);
assert.match(cli, /privacy\.headers=x-a,x-b/);
assert.match(cli, /privacy\.patterns=jwt,phone/);
assert.match(cli, /'ui\.title=QA Inspector'/);
assert.match(cli, /'privacy\.urlLimits=\{"\/pay":0\}'/);

// 8. Device adoption grouping
const room = (address, tags, userId = 'Client') => ({
  address,
  tags,
  connections: [{ userId }],
});
const groups = groupDevicesBySettings(
  [
    room('cur-str', { settings: '5' }),
    room('cur-json', { settings: '{"version":5}' }),
    room('old-str', { settings: '4' }),
    room('old-json', { settings: '{"version":2}' }),
    room('unsup-none', {}),
    room('unsup-bad', { settings: '{not-json' }),
    room('debugger', { settings: '5' }, 'Debugger'),
  ],
  5,
);
assert.deepEqual(
  groups.current.map((r) => r.address),
  ['cur-str', 'cur-json'],
);
assert.deepEqual(
  groups.older.map((r) => r.address),
  ['old-str', 'old-json'],
);
assert.deepEqual(
  groups.unsupported.map((r) => r.address),
  ['unsup-none', 'unsup-bad'],
);

// 9. Formatting & constants sanity
assert.equal(formatBytesShort(null), 'App default');
assert.equal(formatBytesShort(0), '0 B');
assert.equal(formatBytesShort(512), '512 B');
assert.equal(formatBytesShort(65536), '64 KB');
assert.equal(formatBytesShort(1024 * 1024), '1 MB');
assert.equal(DEFAULT_PATTERNS.length, 5);
assert.equal(OPTIONAL_PATTERNS.length, 2);
assert.equal(ALL_PATTERNS.length, 7);
assert.equal(VIEWER_TABS.length, 6);
assert.equal(HIDDEN_MENU_ITEMS.length, 10);

// 10. Draft bridge with mocked sessionStorage
const mem = new Map();
const origStorage = globalThis.sessionStorage;
globalThis.sessionStorage = {
  getItem: (k) => (mem.has(k) ? mem.get(k) : null),
  setItem: (k, v) => mem.set(k, String(v)),
  removeItem: (k) => mem.delete(k),
};
try {
  assert.equal(loadLabDraft(), null);
  assert.equal(
    saveLabDraft({
      draft: updated,
      published: empty,
      project: 'shop',
      projects: { shop: overrideCfg },
      publishedProjects: {},
      version: 7,
      editable: true,
      note: 'test run',
      source: 'settings',
    }),
    true,
  );
  const loaded = loadLabDraft();
  assert.ok(loaded);
  assert.equal(loaded.draft.ui.button.size, 60);
  assert.equal(loaded.project, 'shop');
  assert.equal(loaded.version, 7);
  assert.equal(loaded.editable, true);
  assert.equal(loaded.note, 'test run');
  assert.equal(loaded.projects.shop.ui.title, 'Checkout');

  clearLabDraft();
  assert.equal(loadLabDraft(), null);
} finally {
  if (origStorage === undefined) delete globalThis.sessionStorage;
  else globalThis.sessionStorage = origStorage;
}

// Guard against prototype pollution in setFieldValue
setFieldValue(empty, '__proto__.logspyPolluted', true);
assert.equal(({}).logspyPolluted, undefined);

console.log('settings model: ok');
