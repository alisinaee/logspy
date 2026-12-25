# LOGSPY JavaScript / TypeScript SDKs

Monorepo workspace for the JS/TS LOGSPY clients targeting Wire Protocol v1:

- `@logspy/core` (`packages/core`): Framework-agnostic client, redaction, atoms, history buffer, and WebSocket transport.
- `@logspy/web` (`packages/web`): Browser adapter (`console`, `error`/`unhandledrejection`, `fetch`, `localStorage`/`sessionStorage`).

All packages share the root LOGSPY version via `dart run tool/version.dart`.

## Quick test

```bash
node --test packages/core/test/core.test.ts
```

See [../../docs/protocol.md](../../docs/protocol.md) and [../../protocol/conformance.md](../../protocol/conformance.md) for the wire protocol contract.
