import {
  SHOWN_LINES,
  addTags,
  createBatcher,
  createLogIndex,
  readingWindow,
  saveLogs,
} from './log-queue.js';

const assert = (cond, message) => {
  if (!cond) throw new Error(message);
};

const line = (n) => ({
  id: `line-${n}`,
  time: n,
  logs: [{ value: `[TAG_${n % 3}] line ${n}` }],
});

// 20,000 messages in one go, every tenth of them twice.
const index = createLogIndex('...');
let list = [];
let tags = [];
let batches = 0;
const batcher = createBatcher((batch) => {
  batches += 1;
  const next = index.addConsole(list, batch);
  if (next !== list) tags = addTags(tags, batch);
  list = next;
}, 1);
const started = Date.now();
for (let n = 0; n < 20000; n += 1) {
  batcher.push(line(n));
  if (n % 10 === 0) batcher.push(line(n));
  if (n % 1000 === 999) batcher.flush();
}
batcher.flush();
const took = Date.now() - started;
assert(list.length === 20000, `lines: ${list.length}`);
assert(
  list.every((item, n) => item.id === `line-${n}`),
  'order of lines',
);
assert(batches === 20, `batches: ${batches}`);
assert(tags.join() === 'TAG_0,TAG_1,TAG_2', tags.join());
assert(took < 3000, `took ${took} ms`);
assert(index.addConsole(list, [line(5)]) === list, 'duplicate changed list');
assert(addTags(tags, [line(1)]) === tags, 'known tag changed tags');

// The timer applies the queue by itself, and dropped items never arrive.
const seen = [];
const timed = createBatcher((batch) => seen.push(...batch), 1);
timed.push('a');
timed.push('b');
timed.drop((item) => item === 'a');
await new Promise((resolve) => setTimeout(resolve, 20));
assert(seen.join() === 'b', seen.join());
timed.push('c');
timed.drop();
await new Promise((resolve) => setTimeout(resolve, 20));
assert(seen.join() === 'b', seen.join());

// History sent again after a reload goes in front of the cached lines.
const restored = createLogIndex('...');
let cached = [line(3), line(4)];
restored.restoreConsole(cached);
cached = restored.addConsole(cached, [line(1), line(3), line(5)]);
cached = restored.addConsole(cached, [line(2)]);
assert(
  cached.map((item) => item.time).join() === '1,2,3,4,5',
  cached.map((item) => item.time).join(),
);

// Updates replace their request; new ones are in order of their start.
const network = createLogIndex('...');
let rows = network.mergeNetwork(
  [],
  [
    { id: 'b', startTime: 2, status: 0 },
    { id: 'a', startTime: 1, status: 0 },
    { id: 'b', startTime: 2, status: 201 },
    { id: 'ws', startTime: 3, requestType: 'websocket', response: '...' },
  ],
);
assert(rows.map((row) => row.id).join() === 'a,b,ws', 'order of requests');
assert(rows[1].status === 201 && rows[2].response.length === 0, 'first merge');
rows = network.mergeNetwork(rows, [
  { id: 'a', startTime: 1, status: 500 },
  {
    id: 'ws',
    startTime: 3,
    requestType: 'websocket',
    status: 200,
    response: 'one',
  },
  { id: 'ws', startTime: 3, requestType: 'websocket', status: 0 },
]);
assert(rows.length === 3 && rows[0].status === 500, 'update by id');
assert(rows[2].response[0].data === 'one', 'stream messages kept');

// The cache holds the newest lines only, and fewer when the quota is small.
let stored = '';
const storage = {
  setItem(key, value) {
    if (value.length > 2000) throw new Error('quota');
    stored = value;
  },
};
saveLogs(storage, 'key', list, []);
const kept = JSON.parse(stored).consoleMsg;
assert(kept.length > 0 && kept.length < SHOWN_LINES, `kept ${kept.length}`);
assert(kept[kept.length - 1].id === 'line-19999', 'newest line kept');

// A reader who has scrolled up keeps every line above them.
const all = [1, 2, 3, 4].map(line);
const following = readingWindow(all, all, null, true, 3);
assert(following.shown.length === 3 && !following.anchor, 'newest lines');
let reading = readingWindow(all, all, null, false, 3);
assert(reading.shown[0] === all[1] && reading.unseen === 0, 'start reading');
const more = all.concat([5, 6, 7].map(line));
reading = readingWindow(more, more, reading.anchor, false, 3);
assert(reading.shown[0] === all[1], 'first line moved');
assert(reading.shown.length === 6 && reading.unseen === 3, 'new lines');
const odd = more.filter((item) => item.time % 2);
reading = readingWindow(odd, more, reading.anchor, false, 3);
assert(reading.unseen === 2, `filtered new lines: ${reading.unseen}`);

console.log('log-queue self-test ok');
