export const REDACTED = '<redacted>';

export const DEFAULT_REDACTED_HEADERS: readonly string[] = [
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
];

export const DEFAULT_REDACTED_KEYS: readonly string[] = [
  'password',
  'passwd',
  'pwd',
  'new_password',
  'old_password',
  'current_password',
  'confirm_password',
  'secret',
  'client_secret',
  'client_assertion',
  'private_key',
  'authorization',
  'cookie',
  'set_cookie',
  'jwt',
  'bearer_token',
  'access_token',
  'refresh_token',
  'id_token',
  'auth_token',
  'session_id',
  'session_token',
  'csrf_token',
  'xsrf_token',
  'token',
  'api_key',
  'apikey',
  'otp',
  'pin',
  'cvv',
  'cvv2',
];

export function normalizeKey(key: string): string {
  return key.toLowerCase().replace(/[_-]/g, '');
}

export function buildKeySet(keys: readonly string[] = DEFAULT_REDACTED_KEYS): Set<string> {
  return new Set(keys.map(normalizeKey));
}

export function redactHeaders(
  headers: Array<[string, string]>,
  redactedHeaders: readonly string[] = DEFAULT_REDACTED_HEADERS,
): Array<[string, string]> {
  const blocked = new Set(redactedHeaders.map((h) => h.toLowerCase()));
  return headers.map(([name, value]) => [
    name,
    blocked.has(name.toLowerCase()) ? REDACTED : value,
  ]);
}

export function redactUrl(
  rawUrl: string,
  redactedParams: readonly string[] = DEFAULT_REDACTED_KEYS,
): string {
  try {
    const parsed = new URL(rawUrl);
    if (parsed.password) {
      parsed.password = REDACTED;
    }
    const blocked = buildKeySet(redactedParams);
    let changed = Boolean(parsed.password);
    const paramKeys: string[] = [];
    parsed.searchParams.forEach((_, key) => {
      paramKeys.push(key);
    });
    for (const key of paramKeys) {
      if (blocked.has(normalizeKey(key))) {
        parsed.searchParams.set(key, REDACTED);
        changed = true;
      }
    }
    return changed ? parsed.toString() : rawUrl;
  } catch {
    return rawUrl;
  }
}

export function redactJsonValue(
  value: unknown,
  redactedKeys: readonly string[] = DEFAULT_REDACTED_KEYS,
  seen: WeakSet<object> = new WeakSet(),
): unknown {
  if (value === null || typeof value !== 'object') {
    return value;
  }
  if (seen.has(value)) {
    return '[Circular]';
  }
  seen.add(value);
  if (Array.isArray(value)) {
    return value.map((item) => redactJsonValue(item, redactedKeys, seen));
  }
  const blocked = buildKeySet(redactedKeys);
  const out: Record<string, unknown> = {};
  for (const [k, v] of Object.entries(value as Record<string, unknown>)) {
    out[k] = blocked.has(normalizeKey(k))
      ? REDACTED
      : redactJsonValue(v, redactedKeys, seen);
  }
  return out;
}
