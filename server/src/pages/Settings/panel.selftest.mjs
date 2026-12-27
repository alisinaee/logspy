import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { fieldDocHash, REFERENCE_SLUG } from './docs-url.js';
import {
  exportTexts,
  importTexts,
  listTexts,
  missingPlaceholders,
  setText,
} from './texts-model.js';
import { contrastProblems, contrastRatio } from './colors-model.js';
import { locateServerError } from './server-errors.js';
import {
  ALL_SETTING_KEYS,
  THEME_COLOR_NAMES,
  createEmptySettings,
  diffSettings,
  mergeProjectSettings,
  normalizeSettings,
  validateSettings,
} from './settings-model.js';
import {
  scopeRule,
  searchSettings,
  SECTIONS,
  splitDescription,
} from './search-model.js';

const read = (path) => readFileSync(new URL(path, import.meta.url), 'utf8');
const schema = JSON.parse(read('../../generated/settings-schema.json'));
const reference = read('../../../../docs/settings-reference.md');

// Every setting has a description and a link to a heading of the reference.
for (const field of schema.settings) {
  assert.ok(field.description, `${field.key} has no description`);
  const heading = new RegExp(
    `<a id="${field.docsAnchor}"></a>\\s*\\n#{2,4} \`${field.key}\``,
  );
  assert.match(reference, heading, `${field.key}: no heading for its link`);
  assert.equal(fieldDocHash(field), `#${REFERENCE_SLUG}/${field.docsAnchor}`);
}

// The panel knows every setting, colour and default of the schema.
assert.deepEqual(
  [...ALL_SETTING_KEYS].sort(),
  schema.settings.map((field) => field.key).sort(),
);
assert.deepEqual(
  THEME_COLOR_NAMES,
  schema.settings.find((field) => field.key === 'theme.colors').options,
);

// A save always carries the new fields.
const empty = normalizeSettings({});
assert.equal(empty.tracking.title, null);
assert.deepEqual(empty.theme.colors, {});
const bad = createEmptySettings();
bad.tracking.title = 't'.repeat(61);
bad.theme.colors = { card: 'red' };
assert.deepEqual(Object.keys(validateSettings(bad).errors).sort(), [
  'theme.colors',
  'tracking.title',
]);

// Texts
const english = { a: 'Alpha', b: '{count} items', c: 'Gamma' };
assert.deepEqual(missingPlaceholders(english.b, 'items'), ['{count}']);
assert.deepEqual(missingPlaceholders(english.b, '{count}!'), []);
assert.deepEqual(listTexts(english, { c: 'x', z: 'y' }), ['z', 'c', 'a', 'b']);
assert.deepEqual(listTexts(english, {}, 'alph'), ['a']);
assert.deepEqual(setText({ a: '1' }, 'a', ''), {});
assert.deepEqual(JSON.parse(exportTexts(english, { a: 'x' })).a, 'x');
const imported = importTexts(
  english,
  { a: 'old', c: 'kept' },
  JSON.stringify({ a: 'Alpha', b: 'neu', q: 'no', c: 5 }),
);
assert.deepEqual(imported.overrides, { c: 'kept', b: 'neu' });
assert.equal(imported.skipped.length, 2);
assert.ok(importTexts(english, {}, '[1]').error);

// Contrast
assert.equal(Math.round(contrastRatio('#000000', '#FFFFFF')), 21);
const theme = createEmptySettings().theme;
assert.deepEqual(contrastProblems(theme), []);
theme.colors = { foreground: '#111111' };
assert.ok(contrastProblems(theme).some((p) => p.on === 'background'));
theme.preset = 'light';
assert.deepEqual(contrastProblems(theme), []);

// Refused saves
const where = (message, projects) => locateServerError(message, projects);
assert.deepEqual(where('theme.colors.card must be a #RRGGBB hex color'), {
  project: '',
  key: 'theme.colors',
  tab: 'theme',
});
assert.equal(where('unknown field settings.ui.title.x').key, 'ui.title');
assert.equal(where('tracking.titles is wrong'), null);
assert.equal(where('note must be at most 200 characters'), null);
assert.deepEqual(
  where('projects.a.b: ui.button.size must be from 36 to 80', ['a', 'a.b']),
  { project: 'a.b', key: 'ui.button.size', tab: 'ui' },
);
assert.equal(
  where('projects.shop.strings.overrides: unknown text "x"', ['shop']).project,
  'shop',
);

// Search: label, key and description, every word.
const keys = (query) => [...(searchSettings(schema.settings, query) ?? [])];
assert.equal(searchSettings(schema.settings, '  '), null);
assert.deepEqual(keys('reports.breadcrumbs'), ['reports.breadcrumbs']);
assert.deepEqual(keys('STORE failed'), ['reports.requests']);
assert.ok(keys('allowReports').includes('reports.errors'));
assert.deepEqual(keys('no such setting'), []);
// Every group of the schema has a section.
for (const group of schema.groups) {
  assert.ok(
    SECTIONS.some((section) => section.groups.includes(group.id)),
    `no section for ${group.id}`,
  );
}
for (const field of schema.settings) {
  const { summary } = splitDescription(field.description);
  assert.ok(summary.endsWith('.'), `${field.key}: ${summary}`);
}
assert.equal(splitDescription('One. Two. In code: A.b.').inCode, 'A.b');
assert.equal(scopeRule('privacy.keys'), 'joined');
assert.equal(scopeRule('reports.errors'), 'replaces');

// Reports: always in the saved JSON, checked, merged and in the diff.
const reporting = createEmptySettings();
assert.ok('reports' in JSON.parse(JSON.stringify(normalizeSettings({}))));
reporting.reports.errors = true;
reporting.reports.breadcrumbs = 51;
assert.deepEqual(Object.keys(validateSettings(reporting).errors), [
  'reports.breadcrumbs',
]);
reporting.reports.breadcrumbs = 30;
const saved = JSON.parse(
  JSON.stringify({ settings: normalizeSettings(reporting) }),
);
assert.deepEqual(saved.settings.reports, {
  errors: true,
  requests: null,
  autoScreenshot: null,
  breadcrumbs: 30,
});
assert.deepEqual(
  diffSettings(createEmptySettings(), reporting).map((change) => change.key),
  ['reports.errors', 'reports.breadcrumbs'],
);
assert.equal(
  mergeProjectSettings(reporting, { reports: { errors: false } }).reports
    .errors,
  false,
);
assert.equal(mergeProjectSettings(reporting, {}).reports.errors, true);
assert.equal(where('reports.breadcrumbs must be from 0 to 50').tab, 'reports');

console.log('panel.selftest: ok');
