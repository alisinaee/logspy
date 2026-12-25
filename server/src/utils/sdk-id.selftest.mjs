import {
  LOGSPY_SDK_TYPES,
  isLogspyClient,
  isLogspyNativeClient,
  isLogspyWebClient,
  matchLogspyBrowser,
} from './sdk-id.js';

const assert = (cond, message) => {
  if (!cond) throw new Error(message);
};

assert(LOGSPY_SDK_TYPES.length === 5, 'expected 5 SDK types');

for (const id of LOGSPY_SDK_TYPES) {
  assert(isLogspyClient(id), `expected ${id} to be a LOGSPY client`);
}
assert(isLogspyClient('logspy-kotlin'), 'expected future logspy-* client');
assert(!isLogspyClient('chrome'), 'chrome is not a LOGSPY client');
assert(!isLogspyClient(''), 'empty string is not a LOGSPY client');
assert(!isLogspyClient(undefined), 'undefined is not a LOGSPY client');

assert(isLogspyWebClient('logspy-js'), 'logspy-js is web');
assert(!isLogspyWebClient('logspy'), 'flutter logspy is not web');
assert(!isLogspyWebClient('logspy-swift'), 'swift is not web');
assert(!isLogspyWebClient('logspy-rn'), 'rn is not web');
assert(!isLogspyWebClient('logspy-android'), 'android is not web');

assert(isLogspyNativeClient('logspy'), 'flutter logspy is native');
assert(isLogspyNativeClient('logspy-swift'), 'swift is native');
assert(isLogspyNativeClient('logspy-android'), 'android is native');
assert(isLogspyNativeClient('logspy-rn'), 'rn is native');
assert(!isLogspyNativeClient('logspy-js'), 'logspy-js is not native');

assert(
  JSON.stringify(matchLogspyBrowser('android/14 logspy/1.2.0')) ===
    JSON.stringify({ type: 'logspy', version: '1.2.0' }),
  'match flutter',
);
assert(
  JSON.stringify(matchLogspyBrowser('ipados/18.0 logspy-swift/1.2.0-beta.1')) ===
    JSON.stringify({ type: 'logspy-swift', version: '1.2.0-beta.1' }),
  'match swift',
);
assert(
  JSON.stringify(matchLogspyBrowser('web/0 logspy-js/1.2.0')) ===
    JSON.stringify({ type: 'logspy-js', version: '1.2.0' }),
  'match js',
);
assert(
  JSON.stringify(matchLogspyBrowser('android/15 logspy-android/1.2.0')) ===
    JSON.stringify({ type: 'logspy-android', version: '1.2.0' }),
  'match android',
);
assert(
  JSON.stringify(matchLogspyBrowser('ios/18.0 logspy-rn/1.2.0')) ===
    JSON.stringify({ type: 'logspy-rn', version: '1.2.0' }),
  'match rn',
);
assert(
  matchLogspyBrowser('Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X)') ===
    null,
  'non-logspy UA returns null',
);

console.log('sdk-id self-test ok');
