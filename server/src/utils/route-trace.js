/**
 * Turns runtime console lines into a navigation trail.
 *
 * It reads these lines:
 * - [ROUTE] markers written by the LOGSPY route observer
 * - GO_ROUTE: go, push, pop, replace, and the named forms
 * - matchedLocation dumps (name, uri, path)
 * - Talker route observer: Open/Close route named ..., DialogRoute, ModalBottomSheetRoute
 *
 * A LOGSPY device also files every line under the label of the page it was
 * logged on (its `url`), and a `[ROUTE]` marker under the page on display after
 * the step.
 */

const OPERATIONS =
  'goNamed|pushReplacementNamed|pushReplacement|replaceNamed|popUntil|pushNamed|replace|push|pop|go';

const goPattern = new RegExp(
  `operation=(${OPERATIONS})\\s*(?:location=(\\S*))?(?: name=(.*?))?(?:\\s*query=|$)`,
);

const clean = (value) =>
  String(value || '')
    .replace(/\u001b\[[0-9;]*[a-zA-Z]/g, '')
    .trim();

const stripAngleBrackets = (value) => {
  let out = value;
  let prev;
  do {
    prev = out;
    out = out.replace(/<[^>]*>/g, '');
  } while (out !== prev);
  return out.replace(/[<>]/g, '');
};

const blank = (value) => {
  const text = clean(value);
  if (!text || text === 'null' || text === 'undefined') return '';
  return text;
};

const kindOf = (label) => {
  if (/dialog/i.test(label)) return 'dialog';
  if (/sheet|bottom/i.test(label)) return 'sheet';
  return 'page';
};

/**
 * The page a line was logged on: its address, or its name when it has none.
 * The web SDK sends the http(s) address of the document there, which is none.
 */
const pageLabel = (url) => {
  if (typeof url !== 'string') return '';
  const label = clean(url);
  return /^https?:\/\//i.test(label) ? '' : label;
};

/** Whether a step closes something. A closed page is not an opened one. */
export const isClosing = (operation) =>
  operation === 'close' || operation === 'pop' || operation === 'remove';

// Whether the step puts another page on display.
const isPageMove = (node) =>
  node.kind === 'page' && !node.quiet && !isClosing(node.operation);

/**
 * A `[ROUTE]` marker as people read it. Its last field, the time in
 * milliseconds, is for the Routing tab: the line already shows the time.
 */
export const readableRouteLine = (value) =>
  value.startsWith('[ROUTE]\x1f')
    ? value
        .replace(/\x1f\d+\s*$/, '')
        .split('\x1f')
        // Tag, operation, kind, name, address: a page often has one of both.
        .filter((part, i, parts) => part && !(i === 4 && part === parts[3]))
        .join(' ')
    : value;

export function buildRouteTrace(entries) {
  const nodes = [];
  let page = null;
  // How many steps with the same id came before, in this trace.
  const seen = new Map();

  // An id says what the step is, not where it is in the list: the list loses
  // its first lines once it is full, and every place in it moves.
  const idOf = (patch) => {
    // The first page changes when all its lines are gone.
    if (patch.first) return `route-first-${patch.address || patch.name}`;
    const base = `route-${patch.time || 0}-${patch.operation || 'open'}-${
      patch.kind || 'page'
    }-${patch.address || patch.name || ''}`;
    const count = (seen.get(base) || 0) + 1;
    seen.set(base, count);
    return count === 1 ? base : `${base}-${count}`;
  };

  const add = (patch) => {
    const node = {
      id: idOf(patch),
      time: patch.time || 0,
      operation: patch.operation || 'open',
      kind: patch.kind || 'page',
      name: patch.name || '',
      address: patch.address || '',
      jsonUrl: patch.jsonUrl || '',
      sourceIndex: patch.sourceIndex ?? 0,
    };
    // Only LOGSPY devices have these.
    ['marker', 'shown', 'quiet', 'from', 'sealed', 'first'].forEach((key) => {
      if (patch[key]) node[key] = patch[key];
    });
    nodes.push(node);
    return node;
  };

  // Lines without a page label cannot say where they were logged. The pages that
  // their steps leave open are kept here, so that the page under a closed one
  // gets the lines again.
  let open = []; // bottom first: the nodes that tell of each page
  let dialogs = 0;
  let halves = []; // steps that one of GO_ROUTE and Talker has told
  // The step back, added once a line follows that is not about the same close.
  let pending = null;

  const stepBack = () => {
    if (!pending) return;
    const { to, ...step } = pending;
    pending = null;
    page = add({
      ...step,
      operation: 'back',
      name: to?.name,
      address: to?.address,
      sealed: true,
    });
  };

  // Whether the other source has told this step already.
  const toldBefore = (by, exit, time) => {
    const i = halves.findIndex(
      (half) =>
        half.by !== by &&
        half.exit === exit &&
        Math.abs(time - half.time) < 1500,
    );
    if (i >= 0) halves.splice(i, 1);
    else halves.push({ by, exit, time });
    return i >= 0;
  };

  const keys = (node) => [node.address, node.name].filter(Boolean);

  const leave = (at, time, sourceIndex) => {
    const [closed] = open.splice(at, 1);
    // A page below the one on display takes its place unseen.
    if (at < open.length) return;
    const under = open[open.length - 1];
    pending = {
      time,
      sourceIndex,
      from: closed[0].address || closed[0].name,
      // Not known: the row has no name, but the closed page ends there.
      to: under?.[under.length - 1],
    };
  };

  // Adds the node of a GO_ROUTE or Talker step and follows what it opens.
  const follow = (by, patch) => {
    const { operation, kind, time, sourceIndex } = patch;
    const exit = isClosing(operation);
    // An opened dialog is never what a GO_ROUTE line told.
    const again = (exit || kind === 'page') && toldBefore(by, exit, time);
    if (!again) stepBack();
    const node = absorb(patch);
    if (again) {
      // The other words for the same page, for a later `Close`.
      if (!exit && kind === 'page') open[open.length - 1]?.push(node);
    } else if (operation === 'popUntil') {
      // How far it goes is not told. Its own row takes the later lines.
      open = [];
      dialogs = 0;
    } else if (exit && (kind !== 'page' || (by === 'go' && dialogs > 0))) {
      // GO_ROUTE logs a `pop` for a dialog too.
      dialogs = Math.max(0, dialogs - 1);
    } else if (exit && by === 'go') {
      if (open.length) leave(open.length - 1, time, sourceIndex);
    } else if (exit) {
      const named = keys(patch);
      const at = open.findLastIndex((told) =>
        told.some((other) => keys(other).some((key) => named.includes(key))),
      );
      if (at >= 0) leave(at, time, sourceIndex);
    } else if (kind !== 'page') {
      dialogs += 1;
    } else if (operation === 'go' || operation === 'goNamed') {
      open = [[node]];
      dialogs = 0;
    } else if (/replace/i.test(operation)) {
      open.splice(-1, 1, [node]);
    } else if (!open[open.length - 1]?.includes(node)) {
      open.push([node]);
    }
    return node;
  };

  // A node for a step, or the last one when both lines tell the same step.
  const absorb = (patch) => {
    const last = nodes[nodes.length - 1];
    const near =
      last &&
      patch.operation !== 'fill' &&
      !isClosing(patch.operation) &&
      !isClosing(last.operation) &&
      // Not a step that was told by a line.
      !last.sealed &&
      // A marker is exactly one step.
      !(patch.marker && last.marker) &&
      Math.abs((last.time || 0) - (patch.time || 0)) < 1500 &&
      last.kind === (patch.kind || 'page') &&
      (!last.address || !patch.address || last.address === patch.address) &&
      (!last.name || !patch.name || last.name === patch.name);
    if (patch.operation === 'fill' && (page || last)) {
      const target = page || last;
      if (patch.name) target.name = patch.name;
      if (patch.address) target.address = patch.address;
      if (patch.jsonUrl) target.jsonUrl = patch.jsonUrl;
      return target;
    }
    if (near) {
      if (patch.name && !last.name) last.name = patch.name;
      if (patch.address && !last.address) last.address = patch.address;
      if (patch.jsonUrl) last.jsonUrl = patch.jsonUrl;
      if (patch.kind && patch.kind !== 'page') last.kind = patch.kind;
      if (patch.operation && last.operation === 'open')
        last.operation = patch.operation;
      if (
        patch.sourceIndex != null &&
        (last.sourceIndex == null || patch.sourceIndex < last.sourceIndex)
      ) {
        last.sourceIndex = patch.sourceIndex;
      }
      if (patch.marker) {
        last.marker = true;
        if (patch.shown) last.shown = patch.shown;
        if (patch.quiet) last.quiet = true;
      }
      return last;
    }
    return add(patch);
  };

  const sorted = [...(entries || [])]
    .map((entry) => ({ ...entry, text: clean(entry.text) }))
    .sort((a, b) => (a.time || 0) - (b.time || 0));

  // The page on display, as far as the lines read so far tell.
  let display = '';
  let marked = false;
  let opened = false;

  const read = (entry) => {
    const text = entry.text;
    if (!text) return;
    const marker = text.match(
      /\[ROUTE\]\x1f([^\x1f]*)\x1f([^\x1f]*)\x1f([^\x1f]*)\x1f([^\x1f]*)\x1f([^\x1f]*)\x1f(\d+)/,
    );
    if (marker) {
      marked = true;
      open = [];
      halves = [];
      pending = null;
      const [, , , name, address, jsonUrl] = marker;
      const operation = marker[1] || 'open';
      const kind = marker[2] || 'page';
      const time = Number(marker[6]) || entry.time;
      const shown = pageLabel(entry.url);
      const own = pageLabel(address || name);
      const closing = isClosing(operation);
      // With no line before it, only a popped page is known to have been seen.
      const uncovers =
        kind === 'page' &&
        closing &&
        shown &&
        (display ? shown !== display : operation === 'pop' && shown !== own);
      if (uncovers) {
        page = add({
          time,
          operation: 'back',
          name: shown,
          address: shown.startsWith('/') ? shown : '',
          sourceIndex: entry.index,
          from: name || address,
          shown,
          marker: true,
          sealed: true,
        });
        return;
      }
      const node = absorb({
        time,
        operation,
        kind,
        name,
        address,
        jsonUrl,
        sourceIndex: entry.index,
        shown,
        // Loaded in advance, such as a tab that is not open.
        quiet: kind === 'page' && !closing && shown && own && own !== shown,
        marker: true,
      });
      if (isPageMove(node)) page = node;
      return;
    }
    // A LOGSPY device says with labels and markers where its lines belong.
    const unlabelled = !marked && !pageLabel(entry.url);
    const step = (by, patch) =>
      unlabelled ? follow(by, patch) : absorb(patch);
    // Any other line is logged on the page that is on display by now.
    if (!/GO_ROUTE|operation=|\b(Open|Close)\b.*route/i.test(text)) stepBack();
    if (text.includes('GO_ROUTE') || text.includes('operation=')) {
      const go = text.match(goPattern);
      if (
        go &&
        (text.includes('GO_ROUTE') ||
          text.includes('location=') ||
          text.includes('query='))
      ) {
        const operation = go[1];
        const address = blank(go[2]);
        const name = blank(go[3]);
        const node = step('go', {
          time: entry.time,
          operation,
          kind: 'page',
          name,
          address,
          sourceIndex: entry.index,
        });
        if (!isClosing(operation) && operation !== 'popUntil') page = node;
        return;
      }
    }

    if (text.includes('matchedLocation')) {
      const uri = blank((text.match(/\buri: ([^,}\n]+)/) || [])[1]);
      const path = blank((text.match(/\bpath: ([^,}\n]+)/) || [])[1]);
      const name = blank((text.match(/\bname: ([^,}\n]+)/) || [])[1]);
      const address = uri || path;
      if (!address && !name) return;
      const node = absorb({
        time: entry.time,
        operation: page ? 'fill' : 'open',
        kind: 'page',
        name,
        address,
        sourceIndex: entry.index,
      });
      page = node;
      if (unlabelled && !open.length) open.push([node]);
      return;
    }

    const nav = text.match(/\b(Open|Close)\s+(?:route named\s+)?([^\n]+)/);
    if (!nav) return;
    const operation = nav[1].toLowerCase() === 'close' ? 'close' : 'open';
    const label = nav[2].replace(/\s*Arguments:[\s\S]*$/, '').trim();
    const kind = kindOf(label);
    // Only a route observer's line says that a page opened or closed.
    const tell = /route/i.test(text) ? step : (by, patch) => absorb(patch);
    const node = tell('talker', {
      time: entry.time,
      operation,
      kind,
      name: stripAngleBrackets(label),
      sourceIndex: entry.index,
    });
    if (kind === 'page' && operation === 'open') page = node;
  };

  sorted.forEach((entry) => {
    const label = pageLabel(entry.url);
    // Lines from before the first step: of a recording, or a list that was cut.
    const isMarker = entry.text.includes('[ROUTE]\x1f');
    if (label && !marked && !opened && !isMarker) {
      opened = true;
      // The page the oldest lines were logged on, when its marker is cut.
      add({
        time: entry.time,
        name: label.startsWith('/') ? '' : label,
        address: label.startsWith('/') ? label : '',
        sourceIndex: entry.index,
        sealed: true,
        first: true,
      });
    }
    read(entry);
    if (label) display = label;
  });

  return nodes;
}

export function routeWindow(nodes, id) {
  const index = nodes.findIndex((node) => node.id === id);
  if (index < 0) {
    return {
      start: 0,
      end: Number.POSITIVE_INFINITY,
      startIndex: 0,
      endIndex: Number.POSITIVE_INFINITY,
    };
  }
  const node = nodes[index];
  let end = Number.POSITIVE_INFINITY;
  let endIndex = Number.POSITIVE_INFINITY;
  for (let i = index + 1; i < nodes.length; i += 1) {
    const next = nodes[i];
    const boundary = node.kind !== 'page' || isPageMove(next);
    if (boundary && (next.sourceIndex ?? 0) > (node.sourceIndex ?? -1)) {
      // Also in the same millisecond: then no request is of this page.
      end = next.time || Number.POSITIVE_INFINITY;
      endIndex = next.sourceIndex;
      break;
    }
  }
  return {
    start: node.time || 0,
    end,
    startIndex: node.sourceIndex ?? 0,
    endIndex,
  };
}
