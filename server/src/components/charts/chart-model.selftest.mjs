import assert from 'node:assert/strict';
import {
  bucketLabel,
  niceScale,
  sparkPoints,
  timeTicks,
} from './chart-model.js';

assert.deepEqual(niceScale(0), { max: 1, ticks: [0, 1] });
assert.deepEqual(niceScale(3), { max: 3, ticks: [0, 1, 2, 3] });
assert.deepEqual(niceScale(37), { max: 40, ticks: [0, 10, 20, 30, 40] });
assert.equal(niceScale(1234).max, 1500);

const hours = (n, stepH) =>
  Array.from({ length: n }, (_, i) =>
    new Date(2026, 11, 20, i * stepH).getTime(),
  );
assert.deepEqual(
  timeTicks(hours(24, 1), '24h').map((t) => t.label),
  ['00:00', '04:00', '08:00', '12:00', '16:00', '20:00'],
);
const week = timeTicks(hours(28, 6), '7d');
assert.equal(week.length <= 6, true);
assert.equal(week[0].index, 4);
assert.equal(week[0].label, '21 Dec');
assert.equal(timeTicks(hours(30, 24), '30d').length, 6);
assert.equal(
  bucketLabel(new Date(2026, 0, 2, 9).getTime(), '7d'),
  '2 Jan, 09:00',
);

assert.equal(sparkPoints([], 10, 10), '');
assert.equal(sparkPoints([0, 0], 10, 10), '1,9 9,9');
assert.equal(sparkPoints([0, 4], 10, 10), '1,9 9,1');
console.log('chart-model ok');
