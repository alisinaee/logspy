import assert from 'node:assert/strict';
import { buildCurlCommand, cutText } from './log-format.js';

assert.equal(
  cutText({ kept: 204800, total: 8808038 }),
  'First 200 KB of 8.4 MB',
);
assert.equal(
  cutText({ kept: 204800, total: null }),
  'First 200 KB (full size unknown)',
);
assert.equal(
  cutText({ kept: 0, total: 3 * 1024 * 1024 }),
  'Body not kept (3 MB)',
);
assert.equal(cutText({ kept: 0, total: null }), 'Body not kept');
assert.equal(cutText({ kept: 500, total: 900 }), 'First 500 B of 900 B');
// Old devices send nothing; bad input is ignored.
for (const value of [undefined, null, {}, 'x', { kept: -1 }, { kept: '5' }]) {
  assert.equal(cutText(value), null);
}

const row = {
  url: 'https://example.test/upload',
  method: 'POST',
  requestHeader: [['content-type', 'application/json']],
  requestPayload: '{"a":"start-of-body',
};
assert.match(buildCurlCommand(row), /--data-raw/);

const cut = buildCurlCommand({
  ...row,
  requestTruncated: { kept: 204800, total: 8808038 },
});
assert.doesNotMatch(cut, /--data|start-of-body/);
assert.match(cut, /\n# body incomplete: First 200 KB of 8\.4 MB, left out$/);

console.log('cut-body: ok');
