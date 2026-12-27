# LOGSPY JavaScript / TypeScript SDKs

Monorepo workspace for the JS/TS LOGSPY clients targeting Wire Protocol v1. They are not on npm yet.

- `@logspy/core` (`packages/core`): Framework-agnostic client, redaction, atoms, history buffer, and WebSocket transport.
- `@logspy/web` (`packages/web`): Browser adapter. It captures `console`, errors (`error`/`unhandledrejection`), `fetch`, `XMLHttpRequest`, history routes and `localStorage`. It does not capture `sessionStorage` or response bodies.

Packages in this workspace are versioned and released independently from Flutter/Dart via `js-v*` tags (`dart run tool/version.dart set-sdk js <version>`).

## What is hidden

Secrets are replaced by `<redacted>` on the device, before anything is kept or sent: in log lines and objects, errors, routes, URLs, headers, request bodies, storage and user traits. The names (`redactHeaders`, `redactBodyKeys`, `redactQueryParams`) and text patterns (`redactPatterns`) are the same as in the Flutter package. `phone` and `iran_national_id` are off by default:

```ts
import { DEFAULT_REDACT_PATTERNS } from '@logspy/core';
import { initLogSpyWeb } from '@logspy/web';

initLogSpyWeb({
  enabled: true,
  server: '192.168.1.20:6752',
  redactPatterns: [...DEFAULT_REDACT_PATTERNS, 'phone'],
});
```

A list you pass replaces the default one. No rule finds every secret, so do not log what must stay private. These SDKs do not read the privacy rules and settings of the panel yet.

## Quick test

```bash
node --test packages/*/test/*.test.ts
```

See [../../docs/protocol.md](../../docs/protocol.md) and [../../protocol/conformance.md](../../protocol/conformance.md) for the wire protocol contract.
