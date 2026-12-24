import assert from 'node:assert/strict';
import test from 'node:test';
import { resourceKind } from './resource-kind.js';

const row = (requestType, contentType) => ({
  requestType,
  responseHeader: contentType === undefined ? [] : [['Content-Type', contentType]],
});

test('Flutter fetch responses are sorted by content type', () => {
  assert.equal(resourceKind(row('fetch', 'image/png')), 'img');
  assert.equal(resourceKind(row('fetch', 'IMAGE/JPEG; q=1')), 'img');
  assert.equal(resourceKind(row('fetch', 'image/svg+xml')), 'img');
  assert.equal(resourceKind(row('fetch', 'audio/mpeg')), 'media');
  assert.equal(resourceKind(row('fetch', 'video/mp4')), 'media');
  assert.equal(resourceKind(row('fetch', 'font/ttf')), 'font');
  assert.equal(resourceKind(row('fetch', 'application/font-woff2')), 'font');
  assert.equal(resourceKind(row('fetch', 'text/css')), 'css');
  assert.equal(resourceKind(row('fetch', 'application/javascript')), 'script');

  // API responses and responses without a content type stay API calls.
  assert.equal(resourceKind(row('fetch', 'application/json')), 'fetch');
  assert.equal(resourceKind(row('fetch')), 'fetch');
  assert.equal(resourceKind({ requestType: 'fetch' }), 'fetch');

  // Other request types keep their own kind.
  assert.equal(resourceKind(row('websocket', 'image/png')), 'websocket');
  assert.equal(resourceKind(row('img', 'image/png')), 'img');
  assert.equal(resourceKind(row('xhr', 'application/json')), 'xhr');
});
