/**
 * What the Network table knows about a request: its kind, name, size and
 * whether it failed. Plain functions, so that request-info.selftest.mjs can run
 * them.
 */

// What a client says when it only knows how the request was made.
const PLAIN_TYPES = ['', 'fetch', 'xhr', 'mp-request', 'mp-upload'];

const IMAGE_PATH = /\.(png|jpe?g|gif|webp|avif|svg|bmp|ico|heic)$/i;
const MEDIA_PATH =
  /\.(mp3|mp4|m4a|m4v|aac|ogg|wav|flac|webm|mov|m3u8|ttf|otf|woff2?)$/i;

const headerValue = (headers, name) =>
  headers?.find(([key]) => String(key).toLowerCase() === name)?.[1] || '';

/** Same sorting by content type as `kind` in the Flutter package. */
const kindOfContentType = (contentType) => {
  const type = contentType.toLowerCase();
  if (type.startsWith('image/')) return 'image';
  if (/^(audio|video)\//.test(type) || type.includes('font')) return 'media';
  if (/json|text|xml|form/.test(type)) return 'api';
  return 'other';
};

// A request without an answer yet has no content type. Its address may say.
const kindOfUrl = (url) => {
  const text = String(url || '');
  const data = text.match(/^data:([^;,]+)/);
  if (data) return kindOfContentType(data[1]);
  const path = text.split(/[?#]/)[0];
  if (IMAGE_PATH.test(path)) return 'image';
  if (MEDIA_PATH.test(path)) return 'media';
  return 'api';
};

/**
 * @param {{requestType?: string, url?: string, responseHeader?: any}} row
 * @returns {'api'|'image'|'media'|'socket'|'other'|'css'|'js'}
 */
export function requestKind(row) {
  const type = String(row.requestType || '').toLowerCase();
  if (type === 'websocket') return 'socket';
  if (type === 'eventsource') return 'api';
  if (PLAIN_TYPES.includes(type)) {
    const contentType = headerValue(row.responseHeader, 'content-type');
    return contentType ? kindOfContentType(contentType) : kindOfUrl(row.url);
  }
  if (/img|image/.test(type)) return 'image';
  if (/css/.test(type)) return 'css';
  if (/script/.test(type)) return 'js';
  if (/audio|video|font/.test(type)) return 'media';
  return 'other';
}

const statusNumber = (status) => {
  const code = Number.parseInt(status, 10);
  return Number.isNaN(code) ? null : code;
};

/**
 * A WebSocket has 101 or 200 while it is open, 400 after an error, and at the
 * end the code it was closed with. Same words as `statusLabel` of logspy_mcp.
 *
 * @returns {{state: 'pending'|'open'|'error'|'closed', code: number}}
 */
export function socketState(row) {
  const code = statusNumber(row.status) || 0;
  if (!code) return { state: 'pending', code };
  if (code < 400) return { state: 'open', code };
  return { state: code < 1000 ? 'error' : 'closed', code };
}

// A normal close: 1000, 1001 or no code.
const NORMAL_CLOSE = [1000, 1001, 1005];

/** The same rule as `isFailed` of logspy_mcp. */
export function isFailed(row) {
  if (Number(row.readyState) !== 4) return false;
  const status = statusNumber(row.status);
  if (row.requestType === 'websocket') {
    return status !== null && status >= 400 && !NORMAL_CLOSE.includes(status);
  }
  // The JavaScript SDK cannot tell how loading a resource of a page went.
  if (row.responseType === 'resource' && !status) return false;
  return status === null || status === 0 || status >= 400;
}

export const methodLabel = (row) =>
  row.requestType === 'websocket' ? 'WS' : row.method;

/** Milliseconds from start to end, or null while the request runs. */
export function durationOf(row) {
  if (Number(row.readyState) !== 4) return null;
  let cost = Number(row.costTime);
  if (!(cost > 0) && row.startTime && row.endTime) {
    cost = Number(row.endTime) - Number(row.startTime);
  }
  return cost >= 0 ? cost : null;
}

/** The path with its query, and the host apart from it. */
export function requestName(url) {
  const text = String(url || '');
  try {
    const { protocol, host, pathname, search } = new URL(text);
    if (/^(https?|wss?):$/.test(protocol)) {
      return { name: pathname + search, host };
    }
  } catch (e) {
    // A relative address is a name already.
  }
  // A data URL can be megabytes long, and only its start can be seen.
  return { name: text.slice(0, 300), host: '' };
}

export function semanticSize(size) {
  if (size < 1024) return `${size} B`;
  const oneMB = 1024 * 1024;
  if (size < oneMB) return `${(size / 1024).toFixed(1)} kB`;
  return `${(size / oneMB).toFixed(1)} MB`;
}
