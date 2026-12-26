export const LOGSPY_SDK_TYPES = [
  'logspy',
  'logspy-js',
  'logspy-rn',
  'logspy-swift',
  'logspy-android',
];

const LOGSPY_TYPE_RE = /^logspy(?:-[a-z0-9]+)?$/;
const LOGSPY_UA_RE = /\b(logspy(?:-(?:js|rn|swift|android))?)\/([\w.\-+]+)/i;

export function isLogspyClient(type) {
  if (!type) return false;
  return LOGSPY_TYPE_RE.test(String(type).toLowerCase());
}

export function isLogspyWebClient(type) {
  return String(type || '').toLowerCase() === 'logspy-js';
}

export function isLogspyNativeClient(type) {
  return isLogspyClient(type) && !isLogspyWebClient(type);
}

export function matchLogspyBrowser(uaString = '') {
  if (!uaString) return null;
  const match = String(uaString).match(LOGSPY_UA_RE);
  if (!match) return null;
  return {
    type: match[1].toLowerCase(),
    version: match[2],
  };
}
