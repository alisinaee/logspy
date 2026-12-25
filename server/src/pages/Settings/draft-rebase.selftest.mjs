import assert from 'node:assert/strict';
import { carryDraft } from './draft-rebase.js';
import { createEmptySettings } from './settings-model.js';

const make = (change = () => {}) => {
  const settings = createEmptySettings();
  change(settings);
  return settings;
};

const run = ({
  base,
  mine,
  theirs,
  baseP = {},
  mineP = {},
  theirsP = {},
  version = 5,
}) =>
  carryDraft(
    {
      published: base,
      publishedProjects: baseP,
      version: 4,
      draft: mine,
      projects: mineP,
    },
    { settings: theirs, projects: theirsP, version },
  );

// No overlap: their change stays, mine goes on top.
let out = run({
  base: make(),
  mine: make((s) => (s.ui.title = 'Mine')),
  theirs: make((s) => (s.capture.print = false)),
});
assert.equal(out.settings.ui.title, 'Mine');
assert.equal(out.settings.capture.print, false);
assert.deepEqual(out.notice, { version: 5, count: 1, conflicts: [] });

// The same field: mine is kept and named.
out = run({
  base: make(),
  mine: make((s) => (s.ui.title = 'Mine')),
  theirs: make((s) => (s.ui.title = 'Theirs')),
});
assert.equal(out.settings.ui.title, 'Mine');
assert.deepEqual(out.notice.conflicts, ['ui.title']);

// Maps by key.
out = run({
  base: make((s) => (s.theme.colors = { card: '#000000', muted: '#111111' })),
  mine: make((s) => (s.theme.colors = { card: '#222222' })),
  theirs: make(
    (s) =>
      (s.theme.colors = { card: '#333333', muted: '#111111', info: '#444444' }),
  ),
});
assert.deepEqual(out.settings.theme.colors, {
  card: '#222222',
  info: '#444444',
});
assert.deepEqual(out.notice.conflicts, ['theme.colors.card']);

// Lists by items added and removed.
out = run({
  base: make((s) => (s.privacy.keys = ['a', 'b'])),
  mine: make((s) => (s.privacy.keys = ['b', 'mine'])),
  theirs: make((s) => (s.privacy.keys = ['a', 'b', 'theirs', 'MINE'])),
});
assert.deepEqual(out.settings.privacy.keys, ['b', 'theirs', 'MINE']);
assert.equal(out.notice.count, 1);

// A project the other person added stays; one they removed goes, unless I
// edited it.
const titled = (title) => make((s) => (s.ui.title = title));
out = run({
  base: make(),
  mine: make((s) => (s.ui.title = 'x')),
  theirs: make(),
  baseP: { old: titled('o'), edited: titled('e') },
  mineP: { old: titled('o'), edited: titled('e2'), own: titled('n') },
  theirsP: { added: titled('a') },
});
assert.deepEqual(Object.keys(out.projects).sort(), ['added', 'edited', 'own']);
assert.deepEqual(out.notice.conflicts, ['[edited] (project override)']);

// One I removed stays removed, and is named when they edited it.
out = run({
  base: make(),
  mine: make(),
  theirs: make(),
  baseP: { shop: titled('a') },
  theirsP: { shop: titled('b') },
});
assert.deepEqual(out.projects, {});
assert.deepEqual(out.notice.conflicts, ['[shop] (project override)']);

// The server was reset: a lower version is handled the same way.
out = run({
  base: make((s) => (s.ui.title = 'Old')),
  mine: make((s) => {
    s.ui.title = 'Old';
    s.capture.print = false;
  }),
  theirs: make(),
  version: 1,
});
assert.equal(out.settings.ui.title, null);
assert.equal(out.settings.capture.print, false);
assert.equal(out.notice.version, 1);

// Nothing published in between: the draft as it was, without a notice.
out = run({ base: make(), mine: titled('Mine'), theirs: make(), version: 4 });
assert.equal(out.settings.ui.title, 'Mine');
assert.equal(out.notice, null);

console.log('draft rebase selftest: ok');
