import { buildRouteTrace, isClosing, routeWindow } from './route-trace.js';

const assert = (cond, message) => {
  if (!cond) throw new Error(message);
};
const same = (actual, expected, message) =>
  assert(
    JSON.stringify(actual) === JSON.stringify(expected),
    `${message}: ${JSON.stringify(actual)}`,
  );

const START = 1700000000000;

/** A console list as a LOGSPY device fills it. */
const device = () => {
  const entries = [];
  let display = '';
  let time = START;
  const push = (text, at) =>
    entries.push({ index: entries.length, time: at, text, url: display });
  return {
    entries,
    log(count = 2) {
      for (let i = 0; i < count; i += 1) push(`on ${display}`, (time += 50));
    },
    /** A step; `shown` is the page on display after it. */
    step(operation, name, address, shown, { kind = 'page', after = 100 } = {}) {
      display = shown;
      time += after;
      push(
        ['[ROUTE]', operation, kind, name, address, '', time].join('\x1f'),
        time,
      );
    },
  };
};

const windowOf = (entries, nodes, node) => {
  const { startIndex, endIndex } = routeWindow(nodes, node.id);
  return entries.slice(startIndex, endIndex);
};

const hasLogs = (node) =>
  !node.quiet && !['close', 'pop', 'remove'].includes(node.operation);

const rows = (nodes) =>
  nodes.map((node) =>
    [node.operation, node.name, hasLogs(node) ? 'logs' : 'quiet'].join(' '),
  );

/** Every page's window holds the lines of that page, and all of them. */
const checkWindows = (entries, nodes) => {
  let held = 0;
  nodes
    .filter((node) => node.kind === 'page' && hasLogs(node))
    .forEach((node) => {
      const label = node.address || node.name;
      const lines = windowOf(entries, nodes, node).filter((entry) =>
        entry.text.startsWith('on '),
      );
      lines.forEach((entry) =>
        assert(entry.url === label, `${label} holds a line of ${entry.url}`),
      );
      held += lines.length;
    });
  const logged = entries.filter((e) => e.text.startsWith('on ') && e.url);
  assert(held === logged.length, `${held} of ${logged.length} lines`);
};

// A trip through an app.
{
  const app = device();
  app.step('push', '/login', '/login', '/login');
  app.log();
  app.step('push', 'Unnamed page', '', 'Unnamed page');
  app.log();
  app.step('remove', '/login', '/login', 'Unnamed page');
  app.log();
  app.step('push', '/home', '/home', '/home');
  app.log();
  app.step('push', '/lab', '/lab', '/lab');
  app.log();
  app.step('replace', '/home', '/home', '/home');
  app.log();
  app.step('push', 'product/2', '/home/product/2', '/home/product/2');
  app.log();
  app.step('pop', 'product/2', '/home/product/2', '/home');
  app.log();
  app.step('replace', '/lab', '/lab', '/lab');
  app.log();

  const nodes = buildRouteTrace(app.entries);
  same(
    rows(nodes),
    [
      'push /login logs',
      'push Unnamed page logs',
      'remove /login quiet',
      'push /home logs',
      'push /lab logs',
      'replace /home logs',
      'push product/2 logs',
      'back /home logs',
      'replace /lab logs',
    ],
    'trip',
  );
  const back = nodes[7];
  same(
    [back.address, back.from, back.kind],
    ['/home', 'product/2', 'page'],
    'back row',
  );
  checkWindows(app.entries, nodes);
}

// Two steps in one millisecond: a shell and its first page.
{
  const app = device();
  app.step('push', 'Shell', '', 'Shell');
  app.step('push', '/home', '/home', '/home', { after: 0 });
  app.log();
  const nodes = buildRouteTrace(app.entries);
  same(rows(nodes), ['push Shell logs', 'push /home logs'], 'one millisecond');
  const shell = routeWindow(nodes, nodes[0].id);
  same(
    [shell.startIndex, shell.endIndex, shell.end - shell.start],
    [0, 1, 0],
    'the first of two',
  );
  checkWindows(app.entries, nodes);
}

// A page opened twice within a second, and one removed within a second.
{
  const app = device();
  app.step('push', '/a', '/a', '/a');
  app.step('push', '/a', '/a', '/a', { after: 200 });
  app.step('push', '/b', '/b', '/b');
  app.step('remove', '/b', '/b', '/a', { after: 200 });
  app.log();
  const nodes = buildRouteTrace(app.entries);
  same(
    rows(nodes),
    ['push /a logs', 'push /a logs', 'push /b logs', 'back /a logs'],
    'close together',
  );
  checkWindows(app.entries, nodes);
}

// A dialog pushed and popped.
{
  const app = device();
  app.step('push', '/home', '/home', '/home');
  app.log();
  app.step('push', 'Unnamed dialog', '', '/home', { kind: 'dialog' });
  app.log();
  app.step('pop', 'Unnamed dialog', '', '/home', { kind: 'dialog' });
  app.log();
  const nodes = buildRouteTrace(app.entries);
  same(
    rows(nodes),
    ['push /home logs', 'push Unnamed dialog logs', 'pop Unnamed dialog quiet'],
    'dialog',
  );
  checkWindows(app.entries, nodes);
  same(windowOf(app.entries, nodes, nodes[1]).length, 3, 'dialog window');
}

// A page loaded in advance, then removed.
{
  const app = device();
  app.step('push', '/home', '/home', '/home');
  app.log();
  app.step('push', '/cart', '/cart', '/home');
  app.log();
  app.step('remove', '/cart', '/cart', '/home');
  app.log();
  const nodes = buildRouteTrace(app.entries);
  same(
    rows(nodes),
    ['push /home logs', 'push /cart quiet', 'remove /cart quiet'],
    'in advance',
  );
  checkWindows(app.entries, nodes);
}

// A list that starts in the middle.
{
  const app = device();
  app.step('push', '/home', '/home', '/home');
  app.step('push', 'Settings', '', 'Settings');
  app.log(4);
  app.step('pop', 'Settings', '', '/home');
  app.log();
  const cut = app.entries.slice(3).map((entry, index) => ({ ...entry, index }));
  const nodes = buildRouteTrace(cut);
  same(rows(nodes), ['open Settings logs', 'back /home logs'], 'cut list');
  checkWindows(cut, nodes);

  // Cut right before the step back.
  const last = app.entries
    .slice(6)
    .map((entry, index) => ({ ...entry, index }));
  same(rows(buildRouteTrace(last)), ['back /home logs'], 'cut at a pop');
}

// A line of another source and a marker that tell the same step are one.
{
  const app = device();
  app.step('push', '/home', '/home', '/home');
  app.entries.push({
    index: 1,
    time: app.entries[0].time + 5,
    text: 'Open route named /home',
    url: '/home',
  });
  same(buildRouteTrace(app.entries).length, 1, 'marker and line');
}

// Without labels (GO_ROUTE, Talker, matchedLocation, the web SDK) the steps are
// what they were before.
{
  const lines = [
    [1000, 'GO_ROUTE operation=golocation=/home name=home query={}'],
    [1010, 'Open route named /home'],
    [1020, 'matchedLocation: {uri: /home, path: /home, name: home}'],
    [
      5000,
      'GO_ROUTE operation=pushNamedlocation=/product/2 name=product query={}',
    ],
    [9000, 'Open DialogRoute<bool>'],
    [9500, 'Close DialogRoute<bool>'],
    [12000, 'GO_ROUTE operation=pop'],
    [12010, 'Close route named /product/2'],
  ];
  const step = (time, sourceIndex, operation, kind, name, address = '') => ({
    id: `route-${time}-${operation}-${kind}-${address || name}`,
    time,
    operation,
    kind,
    name,
    address,
    jsonUrl: '',
    sourceIndex,
  });
  const expected = [
    step(1000, 0, 'go', 'page', 'home', '/home'),
    step(1010, 1, 'open', 'page', 'home', '/home'),
    step(5000, 3, 'pushNamed', 'page', 'product', '/product/2'),
    step(9000, 4, 'open', 'dialog', 'DialogRoute'),
    step(9500, 5, 'close', 'dialog', 'DialogRoute'),
    step(12000, 6, 'pop', 'page', ''),
    step(12010, 7, 'close', 'page', '/product/2'),
  ];
  for (const url of [undefined, '', 'https://example.test/app']) {
    const entries = lines.map(([time, text], index) => ({
      index,
      time,
      text,
      url,
    }));
    same(buildRouteTrace(entries), expected, `lines only, url ${url}`);
  }
}

// The ids of steps do not move when the list loses its first lines: a full
// list of 2,000 lines moves every index on each new line.
{
  const app = device();
  app.log(2);
  app.step('push', '/home', '/home', '/home', { after: 100 });
  app.log(1);
  app.step('push', '/lab', '/lab', '/lab');
  app.log(1);
  // Two markers of /home in the same millisecond, with a line between them.
  app.step('push', '/home', '/home', '/home', { after: 100 });
  const tie = app.entries[app.entries.length - 1].time;
  app.entries.push({
    index: app.entries.length,
    time: tie,
    text: 'on /home',
    url: '/home',
  });
  app.step('push', '/home', '/home', '/home', { after: 0 });
  app.log(1);

  const full = buildRouteTrace(app.entries);
  const cut = buildRouteTrace(
    app.entries.slice(2).map((entry, index) => ({ ...entry, index })),
  );
  const idsOf = (nodes) =>
    nodes.filter((node) => node.marker).map((node) => node.id);
  same(
    idsOf(cut),
    idsOf(full),
    'ids of the steps after the first lines are cut',
  );
  const ids = full.map((node) => node.id);
  assert(
    new Set(ids).size === ids.length,
    `ids within one trace differ: ${JSON.stringify(ids)}`,
  );
}

// The marker of the page on display is cut: the first node stands for it.
{
  const app = device();
  app.step('push', '/home', '/home', '/home');
  app.log(2);
  app.step('push', '/lab', '/lab', '/lab');
  app.log(1);
  const cut = app.entries.slice(1).map((entry, index) => ({ ...entry, index }));
  const nodes = buildRouteTrace(cut);
  same(
    [nodes[0].first, nodes[0].address, nodes[0].id],
    [true, '/home', 'route-first-/home'],
    'first node after its marker is cut',
  );
}

// Without labels, the page under a closed one gets the lines that follow.
{
  const run = (...lines) => {
    const entries = lines.map((text, index) => ({
      index,
      time: START + index * 1000,
      text,
    }));
    const nodes = buildRouteTrace(entries);
    const told = nodes.map((node) =>
      [node.operation, node.address || node.name, node.from && `<${node.from}`]
        .filter(Boolean)
        .join(' '),
    );
    // The page whose logs hold the last line.
    const owners = nodes
      .filter((node) => node.kind === 'page' && !isClosing(node.operation))
      .filter((node) => {
        const { startIndex, endIndex } = routeWindow(nodes, node.id);
        return startIndex < entries.length && endIndex >= entries.length;
      })
      .map((node) => node.address || node.name);
    return { told, owners };
  };
  const go = (operation, path = '') =>
    `GO_ROUTE operation=${operation}` +
    (path ? `location=${path} name=null query={}` : '');
  const check = (lines, told, owner, message) => {
    const got = run(...lines);
    same(got.told, told, message);
    same(got.owners, [owner], `${message}: owner of the last line`);
  };
  const ab = [go('push', '/a'), 'on a', go('push', '/b'), 'on b'];

  check(
    [...ab, go('pop'), 'on a'],
    ['push /a', 'push /b', 'pop', 'back /a </b'],
    '/a',
    'GO_ROUTE push and pop',
  );
  check(
    ['Open route named /a', 'Open route named /b', 'Close route named /b', 'x'],
    ['open /a', 'open /b', 'close /b', 'back /a </b'],
    '/a',
    'Talker open and close',
  );
  check(
    [...ab, go('push', '/c'), go('pop'), go('pop'), 'on a'],
    [
      'push /a',
      'push /b',
      'push /c',
      'pop',
      'back /b </c',
      'pop',
      'back /a </b',
    ],
    '/a',
    'two pops',
  );
  for (const closed of [
    ['Close DialogRoute<bool>'],
    ['Close DialogRoute<bool>', go('pop')],
  ]) {
    const got = run(...ab, 'Open DialogRoute<bool>', ...closed, 'on b');
    assert(!got.told.some((row) => row.startsWith('back')), 'dialog close');
    same(got.owners, ['/b'], 'the page stays under a dialog');
  }
  check(
    [...ab, go('go', '/c'), go('pop'), 'x'],
    ['push /a', 'push /b', 'go /c', 'pop', 'back </c'],
    '',
    'go starts a new stack',
  );
  check(
    [...ab, go('replace', '/c'), go('pop'), 'x'],
    ['push /a', 'push /b', 'replace /c', 'pop', 'back /a </c'],
    '/a',
    'replace swaps the top page',
  );
  same(run(go('pop'), 'x').told, ['pop'], 'pop on an empty stack');
  check(
    [
      '[GO_ROUTE] | 8:28:30 726ms | operation=push location=/a name=null query={}',
      '[GO_ROUTE] | 8:28:31 726ms | operation=push location=/b name=null query={}',
      '[GO_ROUTE] | 8:28:32 726ms | operation=pop location=null name=null query={}',
      'on a',
    ],
    ['push /a', 'push /b', 'pop', 'back /a </b'],
    '/a',
    'spaces between the fields',
  );
  check(
    [...ab, go('popUntil'), 'x'],
    ['push /a', 'push /b', 'popUntil'],
    '',
    'popUntil names no page',
  );

  // Both sources tell each step of one app: one step back.
  const both = run(
    go('push', '/a'),
    go('push', '/b'),
    go('pop'),
    'Close route named /b',
    'on a',
  );
  same(both.owners, ['/a'], 'GO_ROUTE and Talker');
  same(both.told.filter((row) => row.startsWith('back')).length, 1, 'once');

  // A marker and a line tell the same step: the marker's rows only.
  const app = device();
  app.step('push', '/a', '/a', '/a');
  app.step('push', '/b', '/b', '/b');
  app.entries.push({
    index: 2,
    time: app.entries[1].time + 100,
    text: 'Close route named /b',
    url: '/a',
  });
  app.step('pop', '/b', '/b', '/a', { after: 5 });
  app.log();
  same(
    buildRouteTrace(app.entries).filter((node) => node.operation === 'back')
      .length,
    1,
    'marker and line, one step back',
  );
}

// Nested angle brackets in Talker route names are stripped completely.
{
  const nested = buildRouteTrace([
    {
      index: 0,
      time: 1000,
      text: 'Open DialogRoute<Map<String, int>>',
      url: '/nested',
    },
  ]);
  same(nested[1]?.name, 'DialogRoute', 'nested generic stripped');
}

console.log('route-trace selftest passed');
