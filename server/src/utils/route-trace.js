/**
 * Turns runtime console lines into a navigation trail.
 *
 * It reads these lines:
 * - [ROUTE] markers written by the LOGSPY route observer
 * - GO_ROUTE: go, push, pop, replace, and the named forms
 * - matchedLocation dumps (name, uri, path)
 * - Talker route observer: Open/Close route named ..., DialogRoute, ModalBottomSheetRoute
 */

const OPERATIONS =
  'goNamed|pushReplacementNamed|pushReplacement|replaceNamed|popUntil|pushNamed|replace|push|pop|go';

const goPattern = new RegExp(
  `operation=(${OPERATIONS})(?:location=(\\S*))?(?: name=(.*?))?(?:query=|$)`,
);

const clean = (value) =>
  String(value || '')
    .replace(/\u001b\[[0-9;]*[a-zA-Z]/g, '')
    .trim();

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

const isExit = (operation) =>
  operation === 'close' || operation === 'pop' || operation === 'remove';

const isPageMove = (node) => node.kind === 'page' && !isExit(node.operation);

const sameRoute = (a, b) => {
  if (a.address && b.address) return a.address === b.address;
  if (a.name && b.name) return a.name === b.name;
  return false;
};

/**
 * A `[ROUTE]` marker as people read it. Its last field, the time in
 * milliseconds, is for the Routing tab: the line already shows the time.
 */
export const readableRouteLine = (value) => {
  if (!value.startsWith('[ROUTE]\x1f')) return value;
  const parts = value.replace(/\x1f\d+\s*$/, '').split('\x1f');
  const [tag, operation, kind, name, address, jsonUrl] = parts;
  const fields = [
    tag,
    operation,
    kind,
    name,
    address && address !== name ? address : '',
    jsonUrl,
  ];
  return fields.filter(Boolean).join(' ');
};

export function buildRouteTrace(entries) {
  const nodes = [];
  const seenIds = new Map();
  let page = null;

  // Derived from the entry itself so an open page stays open when older
  // lines are dropped or prepended and array positions shift.
  const makeId = (patch) => {
    const base = patch.entryId
      ? `route-id-${patch.entryId}`
      : `route-${patch.time || 0}-${patch.operation || 'open'}-${
          patch.kind || 'page'
        }-${patch.address || patch.name || ''}`;
    const count = seenIds.get(base) || 0;
    seenIds.set(base, count + 1);
    return count === 0 ? base : `${base}#${count}`;
  };

  const absorb = (patch) => {
    const last = nodes[nodes.length - 1];
    const near =
      !patch.exact &&
      last &&
      patch.operation !== 'fill' &&
      !isExit(patch.operation) &&
      !isExit(last.operation) &&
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
      return last;
    }
    const node = {
      id: makeId(patch),
      time: patch.time || 0,
      operation: patch.operation || 'open',
      kind: patch.kind || 'page',
      name: patch.name || '',
      address: patch.address || '',
      jsonUrl: patch.jsonUrl || '',
      sourceIndex: patch.sourceIndex ?? 0,
    };
    nodes.push(node);
    return node;
  };

  const normalized = (entries || []).map((entry, pos) => ({
    ...entry,
    index: entry.index ?? pos,
    text: clean(entry.text),
  }));

  const sorted = [...normalized]
    .filter((entry) => entry.text)
    .sort((a, b) => (a.time || 0) - (b.time || 0) || a.index - b.index);

  sorted.forEach((entry) => {
    const text = entry.text;
    const marker = text.match(
      /\[ROUTE\]\x1f([^\x1f]*)\x1f([^\x1f]*)\x1f([^\x1f]*)\x1f([^\x1f]*)\x1f([^\x1f]*)\x1f(\d+)/,
    );
    if (marker) {
      const node = absorb({
        entryId: entry.id,
        time: Number(marker[6]) || entry.time,
        operation: marker[1] || 'open',
        kind: marker[2] || 'page',
        name: marker[3],
        address: marker[4],
        jsonUrl: marker[5],
        sourceIndex: entry.index,
        exact: true,
      });
      if (isPageMove(node)) {
        page = node;
      }
      return;
    }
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
        const node = absorb({
          entryId: entry.id,
          time: entry.time,
          operation,
          kind: 'page',
          name,
          address,
          sourceIndex: entry.index,
        });
        if (operation !== 'pop' && operation !== 'popUntil') page = node;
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
        entryId: entry.id,
        time: entry.time,
        operation: page ? 'fill' : 'open',
        kind: 'page',
        name,
        address,
        sourceIndex: entry.index,
      });
      page = node;
      return;
    }

    const nav = text.match(/\b(Open|Close)\s+(?:route named\s+)?([^\n]+)/);
    if (!nav) return;
    const operation = nav[1].toLowerCase() === 'close' ? 'close' : 'open';
    const label = nav[2].replace(/\s*Arguments:[\s\S]*$/, '').trim();
    const kind = kindOf(label);
    const node = absorb({
      entryId: entry.id,
      time: entry.time,
      operation,
      kind,
      name: label.replace(/<[^>]*>/g, ''),
      sourceIndex: entry.index,
    });
    if (kind === 'page' && operation === 'open') page = node;
  });

  if (nodes.length > 0) {
    const firstNodeIndex = Math.min(...nodes.map((n) => n.sourceIndex ?? 0));
    const earlier = normalized
      .filter((entry) => entry.index < firstNodeIndex)
      .sort((a, b) => a.index - b.index)[0];
    if (earlier) {
      const url = blank(earlier.url);
      nodes.unshift({
        id: 'route-before-0',
        time: earlier.time || 0,
        operation: 'open',
        kind: 'page',
        name: url || 'Before first step',
        address: url,
        jsonUrl: '',
        sourceIndex: earlier.index,
      });
    }
  }

  return nodes;
}

/**
 * Returns every `{ start, end, startIndex, endIndex }` interval during which
 * node [id] was active on top of the navigation stack.
 */
export function routeSpans(nodes, id) {
  const spansById = new Map();
  const openSpan = (node, at = node) => {
    const list = spansById.get(node.id) || [];
    list.push({
      start: at.time || 0,
      end: Number.POSITIVE_INFINITY,
      startIndex: at.sourceIndex ?? 0,
      endIndex: Number.POSITIVE_INFINITY,
    });
    spansById.set(node.id, list);
  };
  const closeSpan = (node, at) => {
    const list = spansById.get(node.id);
    if (!list || !list.length) return;
    const last = list[list.length - 1];
    if (last.endIndex === Number.POSITIVE_INFINITY) {
      last.end = at.time || 0;
      last.endIndex = at.sourceIndex ?? 0;
    }
  };

  const pageStack = [];
  const overlayStack = [];
  const isReplace = (op) =>
    op === 'replace' || op === 'pushReplacement' || op === 'replaceNamed';

  for (const node of nodes || []) {
    if (node.kind !== 'page') {
      if (isExit(node.operation)) {
        for (let i = overlayStack.length - 1; i >= 0; i -= 1) {
          if (
            overlayStack[i].kind === node.kind &&
            sameRoute(overlayStack[i], node)
          ) {
            const [closed] = overlayStack.splice(i, 1);
            closeSpan(closed, node);
            break;
          }
        }
      } else {
        overlayStack.push(node);
        openSpan(node);
      }
      continue;
    }

    if (isExit(node.operation)) {
      let matchIdx = -1;
      for (let i = pageStack.length - 1; i >= 0; i -= 1) {
        if (sameRoute(pageStack[i], node)) {
          matchIdx = i;
          break;
        }
      }
      if (matchIdx === -1) continue;
      const wasTop = matchIdx === pageStack.length - 1;
      const [removed] = pageStack.splice(matchIdx, 1);
      if (wasTop) {
        closeSpan(removed, node);
        const resumed = pageStack[pageStack.length - 1];
        if (resumed) openSpan(resumed, node);
      }
      continue;
    }

    if (isReplace(node.operation)) {
      const prev = pageStack.pop();
      if (prev) closeSpan(prev, node);
      pageStack.push(node);
      openSpan(node);
      continue;
    }

    const prev = pageStack[pageStack.length - 1];
    if (prev) closeSpan(prev, node);
    pageStack.push(node);
    openSpan(node);
  }

  return spansById.get(id) || [];
}

export function routeWindow(nodes, id) {
  return (
    routeSpans(nodes, id)[0] || {
      start: 0,
      end: Number.POSITIVE_INFINITY,
      startIndex: 0,
      endIndex: Number.POSITIVE_INFINITY,
    }
  );
}
