import {
  durationOf,
  isFailed,
  methodLabel,
  requestKind,
  requestName,
  semanticSize,
  socketState,
} from './request-info.js';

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

const done = (status, more) => ({ readyState: 4, status, ...more });
const socket = (status, readyState = 4) => ({
  requestType: 'websocket',
  method: 'GET',
  readyState,
  status,
});

equal(isFailed(done(200)), false, '200');
equal(isFailed(done(302)), false, '302');
equal(isFailed(done(404)), true, '404');
equal(isFailed(done(0)), true, 'no answer');
equal(isFailed({ readyState: 1, status: 0 }), false, 'pending');
equal(isFailed({ readyState: 2, status: 500 }), false, 'still loading');
equal(isFailed(done(0, { responseType: 'resource' })), false, 'page resource');
equal(isFailed(socket(101, 1)), false, 'open socket');
equal(isFailed(socket(200)), false, 'socket with messages');
equal(isFailed(socket(400)), true, 'socket error');
equal(isFailed(socket(1000)), false, 'normal close');
equal(isFailed(socket(1001)), false, 'going away');
equal(isFailed(socket(1005)), false, 'close without a code');
equal(isFailed(socket(1006)), true, 'lost connection');
equal(isFailed(socket(4000)), true, 'close by the app');

equal(socketState(socket(0, 0)).state, 'pending', 'connecting');
equal(socketState(socket(101, 1)).state, 'open', 'open');
equal(socketState(socket(400)).state, 'error', 'error');
equal(socketState(socket(4000)).state, 'closed', 'closed');
equal(methodLabel(socket(101)), 'WS', 'socket method');
equal(methodLabel({ method: 'POST' }), 'POST', 'method');

equal(
  requestName('https://example.test:8080/photo/1/240?x=1#y').name,
  '/photo/1/240?x=1',
  'path and query',
);
equal(
  requestName('https://example.test:8080/a').host,
  'example.test:8080',
  'host',
);
equal(requestName('https://example.test').name, '/', 'root');
equal(requestName('api/users').name, 'api/users', 'relative');
equal(requestName('data:image/png;base64,AA').host, '', 'data URL');

equal(durationOf(done(200, { costTime: 12 })), 12, 'cost');
equal(
  durationOf(done(200, { costTime: 0, startTime: 100, endTime: 130 })),
  30,
  'from start and end',
);
equal(durationOf({ readyState: 1, costTime: 0 }), null, 'running');

equal(semanticSize(44), '44 B', 'bytes');
equal(semanticSize(1229), '1.2 kB', 'kilobytes');
equal(semanticSize(3 * 1024 * 1024), '3.0 MB', 'megabytes');

console.log('request-info selftest passed');
