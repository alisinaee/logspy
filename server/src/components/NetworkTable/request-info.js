/**
 * What the Network table knows about a request: what kind it is. Plain
 * functions, so that request-info.selftest.mjs can run them.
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
