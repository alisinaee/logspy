export const LOST_REQUEST_BODIES = new Set([
  '[object TypedArray]',
  '[object Blob]',
  '[object ArrayBuffer]',
  '[object Object]',
]);

// What LOGSPY writes in place of a request body it did not keep.
const BODY_NOTE_REGEX =
  /^\((?:stream|(?:binary|image), [\d.]+ [KM]?B|(?:text|json), [\d.]+ \w+, over the limit|body over the \d+ KB limit)\)$/;

export const shellQuote = (value) =>
  `'${String(value ?? '').replace(/'/g, `'\\''`)}'`;

const HTTP_METHOD_TOKEN = /^[A-Za-z0-9_-]+$/;

const safeMethod = (method) => {
  const value = String(method || 'GET');
  return HTTP_METHOD_TOKEN.test(value) ? value : shellQuote(value);
};

const safeFormFileName = (raw) => {
  const cleaned = String(raw ?? '')
    .replace(/[\x00-\x1F\x7F]/g, '')
    .trim();
  if (
    !cleaned ||
    cleaned.includes('/') ||
    cleaned.includes('\\') ||
    cleaned.includes(';') ||
    cleaned === '.' ||
    cleaned === '..' ||
    cleaned.startsWith('~') ||
    cleaned.startsWith('-') ||
    cleaned.startsWith('@') ||
    cleaned.startsWith('<')
  ) {
    return '';
  }
  return cleaned;
};

/**
 * The --form value that sends a file, or null when it cannot be sent safely.
 * curl ends the name at the first "=", and reads a comma outside of quotes as
 * the start of another file.
 */
const formFile = (name, rawFileName) => {
  const file = safeFormFileName(rawFileName);
  if (!file || String(name).includes('=')) return null;
  return /[,"\x5c]/.test(file)
    ? `${name}=@"${file.replace(/\\/g, '\\\\').replace(/"/g, '\\"')}"`
    : `${name}=@${file}`;
};

const SECRET_HEADER_NAMES = new Set([
  'authorization',
  'proxy-authorization',
  'cookie',
  'set-cookie',
  'x-api-key',
  'x-auth-token',
  'x-access-token',
  'x-csrf-token',
  'x-xsrf-token',
  'x-session-token',
  'x-session-id',
]);

const HEADER_KEYS = new Set([
  'requestheader',
  'responseheader',
  'requestheaders',
  'responseheaders',
]);

const isSecretHeaderName = (name) =>
  typeof name === 'string' &&
  SECRET_HEADER_NAMES.has(name.trim().toLowerCase());

export const fileNameFromPlaceholder = (value) => {
  const text = String(value ?? '');
  if (!text.startsWith('(file')) return null;
  const quoted = text.match(/\bname="([^"]*)"/);
  if (quoted) return quoted[1];
  const named = text.match(/\bname=(.*?)\s+(?:type=|size=)/);
  if (named) return named[1].trim();
  const bare = text.match(/\bname=([^)]+)/);
  if (bare) return bare[1].trim();
  return '';
};

const contentTypeOf = (headers) => {
  const found = headers?.find(
    ([key]) => String(key).toLowerCase() === 'content-type',
  );
  return String(found?.[1] || '').toLowerCase();
};

const skipHeader = (key) => {
  const name = String(key).toLowerCase();
  return name === 'content-length' || name === 'host';
};

const cookieHeader = (cookie) => {
  if (!cookie) return '';
  if (Array.isArray(cookie)) {
    return cookie
      .filter((item) => item?.name)
      .map((item) => `${item.name}=${item.value ?? ''}`)
      .join(';');
  }
  return Object.entries(cookie)
    .map(([key, item]) => `${key}=${item?.value ?? ''}`)
    .join(';');
};

export const lostRequestBody = (payload, contentType) => {
  if (typeof payload !== 'string') return null;
  if (LOST_REQUEST_BODIES.has(payload) || BODY_NOTE_REGEX.test(payload)) {
    return payload;
  }
  // An image is kept as a data URL. An app can also send one as text.
  if (contentType.startsWith('image/') && payload.startsWith('data:image/')) {
    return payload.slice(5).split(';')[0];
  }
  return null;
};

const byteText = (bytes) => {
  if (bytes < 1024) return `${bytes} B`;
  const inKb = bytes < 1024 * 1024;
  const value = bytes / (inKb ? 1024 : 1024 * 1024);
  return `${Number(value.toFixed(1))} ${inKb ? 'KB' : 'MB'}`;
};

const isBytes = (value) => Number.isFinite(value) && value >= 0;

/**
 * What to say about a body the device did not keep whole, from
 * `requestTruncated` / `responseTruncated`. `null` for a whole body, and for
 * devices that do not send these fields.
 *
 * @param {{kept?: number, total?: number | null} | null | undefined} cut
 * @returns {string | null}
 */
export const cutText = (cut) => {
  if (!cut || typeof cut !== 'object' || !isBytes(cut.kept)) return null;
  const total = isBytes(cut.total) ? byteText(cut.total) : '';
  if (cut.kept === 0) return `Body not kept${total ? ` (${total})` : ''}`;
  return `First ${byteText(cut.kept)} ${
    total ? `of ${total}` : '(full size unknown)'
  }`;
};

export const buildCurlCommand = (row, cookie) => {
  const { url, method, requestHeader, requestPayload, withCredentials } =
    row || {};
  // With -X HEAD, curl waits for a body that never comes.
  const isHead = String(method || '').toUpperCase() === 'HEAD';
  const lines = [
    `curl ${isHead ? '--head' : `-X ${safeMethod(method)}`} ${shellQuote(
      url || '',
    )}`,
  ];
  const contentType = contentTypeOf(requestHeader);
  const isMultipart = contentType.includes('multipart/form-data');
  requestHeader?.forEach(([key, value]) => {
    if (skipHeader(key)) return;
    if (isMultipart && String(key).toLowerCase() === 'content-type') return;
    lines.push(`  -H ${shellQuote(`${key}: ${value}`)}`);
  });
  if (withCredentials && cookie) {
    const cookieInfo = cookieHeader(cookie);
    if (cookieInfo) lines.push(`  -H ${shellQuote(`cookie: ${cookieInfo}`)}`);
  }

  const notes = [];
  const lost = lostRequestBody(requestPayload, contentType);
  const cut = cutText(row?.requestTruncated);
  if (cut) {
    // Only the start was recorded. Sending it would pass for the whole body.
    notes.push(`body incomplete: ${cut}, left out`);
  } else if (isHead) {
    if (requestPayload?.length) {
      notes.push('body left out: curl sends none with --head');
    }
  } else if (typeof requestPayload === 'string') {
    if (lost) {
      notes.push(`body not captured: ${lost}`);
    } else if (requestPayload) {
      lines.push(`  --data-raw ${shellQuote(requestPayload)}`);
    }
  } else if (requestPayload?.length) {
    if (isMultipart) {
      requestPayload.forEach(([key, value]) => {
        const fileName = fileNameFromPlaceholder(value);
        if (fileName === null) {
          // --form would read a file for a value that starts with @.
          lines.push(`  --form-string ${shellQuote(`${key}=${value}`)}`);
          return;
        }
        const file = formFile(key, fileName);
        if (!file) {
          // A line break would end the comment, and the rest would run.
          notes.push(
            `file not captured: ${String(key).replace(/[\r\n]+/g, ' ')}`,
          );
          return;
        }
        lines.push(`  --form ${shellQuote(file)}`);
      });
    } else if (contentType.includes('application/x-www-form-urlencoded')) {
      requestPayload.forEach(([key, value]) => {
        lines.push(`  --data-urlencode ${shellQuote(`${key}=${value}`)}`);
      });
    } else {
      lines.push(
        `  --data-raw ${shellQuote(
          JSON.stringify(Object.fromEntries(requestPayload)),
        )}`,
      );
    }
  } else if (requestPayload && typeof requestPayload === 'object') {
    lines.push(`  --data-raw ${shellQuote(JSON.stringify(requestPayload))}`);
  }

  const command = lines.join(' \\\n');
  return notes.length ? `${command}\n# ${notes.join('; ')}` : command;
};

const redactCookieValue = (value) => {
  if (typeof value === 'string') return '<redacted>';
  if (Array.isArray(value)) return value.map((item) => redactCookieEntry(item));
  if (value && typeof value === 'object') {
    const next = { ...value };
    if ('value' in next) next.value = '<redacted>';
    return next;
  }
  return '<redacted>';
};

const redactCookieEntry = (item) => {
  if (typeof item === 'string') return '<redacted>';
  if (!item || typeof item !== 'object') return item;
  if ('value' in item) return { ...item, value: '<redacted>' };
  return item;
};

const redactHeaderList = (headers) => {
  if (!Array.isArray(headers)) return headers;
  return headers.map((item) => {
    if (
      Array.isArray(item) &&
      item.length === 2 &&
      isSecretHeaderName(item[0])
    ) {
      return [item[0], '<redacted>'];
    }
    if (item && typeof item === 'object' && !Array.isArray(item)) {
      const name = item.name || item.key;
      if (isSecretHeaderName(name) && 'value' in item) {
        return { ...item, value: '<redacted>' };
      }
    }
    return item;
  });
};

export const redactSecrets = (value, seen = new Set()) => {
  if (value === null || typeof value !== 'object') return value;
  if (seen.has(value)) return '[Circular]';
  seen.add(value);
  if (Array.isArray(value)) {
    const list = value.map((item) => redactSecrets(item, seen));
    seen.delete(value);
    return list;
  }
  const result = {};
  Object.entries(value).forEach(([key, item]) => {
    const lower = key.toLowerCase();
    if (HEADER_KEYS.has(lower)) {
      result[key] = redactHeaderList(item);
      return;
    }
    if (lower === 'cookie' || lower === 'cookies') {
      result[key] = redactCookieValue(item);
      return;
    }
    result[key] = redactSecrets(item, seen);
  });
  seen.delete(value);
  return result;
};

const ANSI_REGEX = /\x1b\[[0-9;]*[a-zA-Z]/g;

export const stripAnsi = (value) => String(value ?? '').replace(ANSI_REGEX, '');

const BOX_CHARS_REGEX = /[┌┐└┘│├┤┬┴┼─]/;

export const isBoxSeparator = (line) => {
  const stripped = stripAnsi(line).trim();
  if (!stripped) return false;
  return (
    /^[┌┐└┘│├┤┬┴┼─\s_\-]+$/.test(stripped) && BOX_CHARS_REGEX.test(stripped)
  );
};

export const stripBoxBorder = (line) => {
  const cleaned = stripAnsi(line);
  return cleaned.replace(/^[ \t]*│ ?/, '').replace(/ ?│[ \t]*$/, '');
};

export function createBoxLineGrouper(onFlush) {
  let inBox = false;
  let lines = [];
  let firstMeta = null;

  const flush = () => {
    if (!lines.length) {
      inBox = false;
      firstMeta = null;
      return;
    }
    const joined = lines.join('\n');
    onFlush({
      message: joined,
      level: firstMeta?.level || 'log',
      meta: firstMeta,
    });
    lines = [];
    firstMeta = null;
    inBox = false;
  };

  const feedOneLine = (rawLine, meta) => {
    const rawStr = String(rawLine ?? '');
    const hasStart = /[┌]/.test(rawStr);
    const hasEnd = /[└┘]/.test(rawStr);
    const hasBoxChar = BOX_CHARS_REGEX.test(rawStr);

    if (hasStart) {
      flush();
      inBox = true;
      if (!isBoxSeparator(rawStr)) {
        const content = stripBoxBorder(rawStr);
        if (content) {
          lines.push(content);
          if (!firstMeta) firstMeta = meta;
        }
      }
      return;
    }

    if (inBox) {
      if (hasEnd) {
        if (!isBoxSeparator(rawStr)) {
          const content = stripBoxBorder(rawStr);
          if (content) {
            lines.push(content);
            if (!firstMeta) firstMeta = meta;
          }
        }
        flush();
        return;
      }

      if (hasBoxChar) {
        if (isBoxSeparator(rawStr)) {
          return;
        }
        const content = stripBoxBorder(rawStr);
        if (!firstMeta) firstMeta = meta;
        lines.push(content);
        return;
      }

      // A normal line flushes the open group
      flush();
    }

    // Normal line not in box
    if (isBoxSeparator(rawStr)) return;
    onFlush({
      message: stripAnsi(rawStr),
      level: meta?.level || 'log',
      meta,
    });
  };

  const feed = (rawArg, meta) => {
    const rawStr = String(rawArg ?? '');
    const splitLines = rawStr.split(/\r?\n/);
    for (const line of splitLines) {
      feedOneLine(line, meta);
    }
  };

  return { feed, flush };
}
