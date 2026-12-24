// Flutter reports every request except WebSocket as 'fetch', so requestType
// alone cannot tell an image from an API call. These request types are too
// generic to say what the response is, so the response content type decides.
const GENERIC_REQUEST_TYPES = new Set(['fetch', 'xhr']);

const FONT_MIME_TYPES = new Set([
  'application/font-sfnt',
  'application/font-woff',
  'application/font-woff2',
  'application/vnd.ms-fontobject',
  'application/x-font-otf',
  'application/x-font-ttf',
  'application/x-font-woff',
]);

const SCRIPT_MIME_TYPES = new Set([
  'application/ecmascript',
  'application/javascript',
  'application/x-javascript',
  'text/ecmascript',
  'text/javascript',
]);

const responseMimeType = (row) => {
  const header = (row.responseHeader || []).find(
    ([key]) => String(key).toLowerCase() === 'content-type',
  );
  return String(header?.[1] ?? '')
    .split(';')[0]
    .trim()
    .toLowerCase();
};

/**
 * The kind a row is filtered by: the response content type for generic
 * requests ('img', 'media', 'font', 'css', 'script'), else the requestType.
 */
export const resourceKind = (row) => {
  const requestType = row.requestType ?? '';
  if (!GENERIC_REQUEST_TYPES.has(requestType)) return requestType;

  const mime = responseMimeType(row);
  if (mime.startsWith('image/')) return 'img';
  if (mime.startsWith('audio/') || mime.startsWith('video/')) return 'media';
  if (mime.startsWith('font/') || FONT_MIME_TYPES.has(mime)) return 'font';
  if (mime === 'text/css') return 'css';
  if (SCRIPT_MIME_TYPES.has(mime)) return 'script';
  return requestType;
};
