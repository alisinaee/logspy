import assert from 'node:assert/strict';
import {
  appendToken,
  formatTagFilter,
  parseSearchQuery,
  tokenize,
} from './search-query.js';

assert.deepEqual(tokenize('os:"iOS 18" tag:env:prod checkout'), [
  'os:iOS 18',
  'tag:env:prod',
  'checkout',
]);

assert.deepEqual(
  parseSearchQuery(
    'is:regressed kind:error os:"iOS 18" version:2.4.1 user:alice tag:env:prod cart failed',
  ),
  {
    regressed: true,
    kind: 'error',
    os: 'iOS 18',
    version: '2.4.1',
    user: 'alice',
    tag: 'env:prod',
    text: 'cart failed',
  },
);

assert.deepEqual(parseSearchQuery('is:resolved unknown:foo bar'), {
  status: 'resolved',
  text: 'unknown:foo bar',
});

assert.equal(appendToken('checkout', 'is:regressed'), 'checkout is:regressed');
assert.equal(
  appendToken('checkout is:regressed', 'is:regressed'),
  'checkout is:regressed',
);
assert.equal(formatTagFilter('env', 'prod'), 'tag:env:prod');
console.log('search-query ok');
