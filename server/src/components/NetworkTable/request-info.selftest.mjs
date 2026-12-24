import { requestKind } from './request-info.js';

const equal = (actual, expected, label) => {
  if (actual !== expected) {
    throw new Error(`${label}: expected ${expected}, got ${actual}`);
  }
};

const fetched = (contentType, url = 'https://example.test/a') => ({
  requestType: 'fetch',
  url,
  responseHeader: contentType ? [['Content-Type', contentType]] : null,
});

// A Flutter device calls everything but a WebSocket `fetch`.
equal(requestKind(fetched('image/jpeg')), 'image', 'jpeg');
equal(requestKind(fetched('application/json; charset=utf-8')), 'api', 'json');
equal(requestKind(fetched('text/plain')), 'api', 'text');
equal(requestKind(fetched('video/mp4')), 'media', 'video');
equal(requestKind(fetched('font/woff2')), 'media', 'font');
equal(requestKind(fetched('application/octet-stream')), 'other', 'binary');
// The content type wins over the address.
equal(
  requestKind(fetched('application/json', 'https://example.test/a.png')),
  'api',
  'json from a .png address',
);
// Pending rows go by the address.
equal(
  requestKind(fetched('', 'https://example.test/a.PNG?w=1')),
  'image',
  'pending png',
);
equal(
  requestKind(fetched('', 'https://example.test/a.mp3')),
  'media',
  'pending mp3',
);
equal(
  requestKind(fetched('', 'https://example.test/users?avatar=a.png')),
  'api',
  'pending api call',
);
// Types that say more than `fetch`, mostly from the JavaScript SDK.
equal(requestKind({ requestType: 'websocket' }), 'socket', 'websocket');
equal(requestKind({ requestType: 'eventsource' }), 'api', 'eventsource');
equal(requestKind({ requestType: 'img' }), 'image', 'img');
equal(requestKind({ requestType: 'css' }), 'css', 'css');
equal(requestKind({ requestType: 'script' }), 'js', 'script');
equal(requestKind({ requestType: 'video' }), 'media', 'video element');
equal(requestKind({ requestType: 'ping' }), 'other', 'beacon');

console.log('request-info selftest passed');
