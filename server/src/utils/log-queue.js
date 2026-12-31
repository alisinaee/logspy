/**
 * Takes in a device's lines and requests in batches. A device can send
 * thousands a second, so nothing here may look through all earlier lines for
 * each new one.
 */

/** The newest lines the console shows, and the most kept for a reload. */
export const SHOWN_LINES = 2000;

/**
 * The most lines and requests the panel keeps in memory for one device. Past
 * this the oldest go. A device that logs a thousand lines a second would
 * otherwise grow the page until it dies, and copy the whole list on each batch.
 */
export const MAX_STORED_LINES = 20000;
export const MAX_STORED_REQUESTS = 2000;
export const BATCH_MS = 100;

/**
 * Collects items and hands them on together. A timer rather than
 * requestAnimationFrame, so that a hidden tab keeps up.
 */
export function createBatcher(apply, delay = BATCH_MS) {
  let items = [];
  let timer = null;
  const stop = () => {
    clearTimeout(timer);
    timer = null;
  };
  const flush = () => {
    stop();
    if (!items.length) return;
    const batch = items;
    items = [];
    apply(batch);
  };
  return {
    push(item) {
      items.push(item);
      if (timer === null) timer = setTimeout(flush, delay);
    },
    flush,
    /** Forgets the waiting items, or only those `match` picks. */
    drop(match) {
      items = match ? items.filter((item) => !match(item)) : [];
      if (!items.length) stop();
    },
  };
}

const isStream = (row) =>
  row.requestType === 'websocket' || row.requestType === 'eventsource';

const streamMessage = (row) => ({
  id: row.lastEventId,
  timestamp: row.endTime,
  data: row.response,
});

/**
 * The ids of the lines and the places of the requests that are in the lists,
 * kept beside them. Both functions return the list they were given when nothing
 * changed, and a new one otherwise.
 */
export function createLogIndex(
  placeholder,
  { maxLines = MAX_STORED_LINES, maxRequests = MAX_STORED_REQUESTS } = {},
) {
  const ids = new Set();
  const places = new Map();
  // A device sends its history again after a reload. Lines older than the
  // cached ones, which are only the newest, belong in front of them.
  let floor = 0;
  let head = 0;
  // Lines older than this were dropped for room. They stay dropped when the
  // device sends its history again.
  let dropped = 0;

  const resetConsole = () => {
    ids.clear();
    floor = 0;
    head = 0;
    dropped = 0;
  };
  // Trims in steps of a tenth, so that a full list is not copied for each batch.
  const room = (max) => Math.floor(max / 10);
  const trimConsole = (list) => {
    if (list.length <= maxLines + room(maxLines)) return list;
    const cut = list.length - maxLines;
    for (let i = 0; i < cut; i++) {
      if (list[i].id) ids.delete(list[i].id);
    }
    dropped = Math.max(dropped, list[cut - 1].time || 0);
    head = Math.max(0, head - cut);
    return list.slice(cut);
  };
  const trimNetwork = (list) => {
    if (list.length <= maxRequests + room(maxRequests)) return list;
    const next = list.slice(list.length - maxRequests);
    place(next);
    return next;
  };
  const resetNetwork = () => places.clear();
  const place = (list) => {
    places.clear();
    list.forEach((row, index) => places.set(row.id, index));
  };

  return {
    resetConsole,
    resetNetwork,
    restoreConsole(list) {
      resetConsole();
      list.forEach((item) => item.id && ids.add(item.id));
      floor = list[0]?.time || 0;
    },
    restoreNetwork: place,
    addConsole(list, incoming) {
      const older = [];
      const newer = [];
      incoming.forEach((item) => {
        if (item.time < dropped) return;
        if (item.id) {
          if (ids.has(item.id)) return;
          ids.add(item.id);
        }
        (item.time < floor ? older : newer).push(item);
      });
      if (!older.length) {
        return newer.length ? trimConsole(list.concat(newer)) : list;
      }
      const next = list.slice(0, head).concat(older, list.slice(head), newer);
      head += older.length;
      return trimConsole(next);
    },
    mergeNetwork(list, incoming) {
      if (!incoming.length) return list;
      const next = list.slice();
      let unsorted = false;
      incoming.forEach((row) => {
        const index = places.get(row.id);
        const previous = index === undefined ? undefined : next[index];
        if (isStream(row)) {
          if (previous) {
            // Only a message (status 200) adds to what arrived before; 'open'
            // and 'error' events carry no response.
            row.response =
              row.status === 200
                ? [...previous.response, streamMessage(row)]
                : previous.response;
          } else {
            row.response =
              row.response && row.response !== placeholder
                ? [streamMessage(row)]
                : [];
          }
        }
        if (previous) {
          next[index] = row;
          return;
        }
        const last = next[next.length - 1];
        if (last && row.startTime < last.startTime) unsorted = true;
        places.set(row.id, next.length);
        next.push(row);
      });
      if (unsorted) {
        next.sort((a, b) => a.startTime - b.startTime);
        place(next);
      }
      return trimNetwork(next);
    },
  };
}

/** A line's values as one text, for the search and the tags. */
export const lineText = (item) =>
  (item.logs || [])
    .map((log) =>
      typeof log.value === 'string'
        ? log.value
        : JSON.stringify(log.value ?? ''),
    )
    .join(' ');

/** @returns {string[]} */
export const tagsOf = (text) =>
  (text.match(/\[([A-Z0-9_]+)\]/g) || []).map((tag) => tag.slice(1, -1));

/** `known` with the tags of the new lines; `known` itself when none are new. */
export function addTags(known, items) {
  const found = new Set(known);
  items.forEach((item) =>
    tagsOf(lineText(item)).forEach((tag) => found.add(tag)),
  );
  return found.size === known.length ? known : [...found].sort();
}

/**
 * Caches the newest lines and requests. When they do not fit the quota, it
 * keeps fewer rather than none.
 */
export function saveLogs(storage, key, consoleMsg, networkMsg) {
  for (let limit = SHOWN_LINES; limit >= 1; limit = Math.floor(limit / 4)) {
    try {
      storage.setItem(
        key,
        JSON.stringify({
          consoleMsg: consoleMsg.slice(-limit),
          networkMsg: networkMsg.slice(-limit),
        }),
      );
      return;
    } catch (error) {
      /* quota: try again with fewer */
    }
  }
}

/**
 * The lines the console shows of those that pass its filters (`rows`, out of
 * `all`). While it follows, these are the newest ones. Once the reader has
 * scrolled up, `anchor` keeps the first line in place, so that nothing above
 * the reader is dropped, and counts the lines that came in since.
 */
export function readingWindow(rows, all, anchor, following, max = SHOWN_LINES) {
  const newest = rows.length > max ? rows.slice(-max) : rows;
  if (following || !rows.length) {
    return { shown: newest, anchor: null, unseen: 0 };
  }
  let start = anchor ? rows.indexOf(anchor.first) : -1;
  if (start < 0) start = rows.length - newest.length;
  let seen = anchor ? all.lastIndexOf(anchor.last) : -1;
  if (seen < 0) seen = all.length - 1;
  const fresh = new Set(all.slice(seen + 1));
  return {
    shown: start ? rows.slice(start) : rows,
    anchor: { first: rows[start], last: all[seen] },
    unseen: fresh.size ? rows.filter((row) => fresh.has(row)).length : 0,
  };
}
