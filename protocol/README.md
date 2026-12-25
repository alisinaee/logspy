# LOGSPY Protocol v1

This folder holds the cross-language conformance contract for every SDK that connects to `logspy-server` (Flutter/Dart, JS/TS, React Native, Swift, and Android).

- Human-readable wire specification: [../docs/protocol.md](../docs/protocol.md)
- Implementation & verification checklist: [conformance.md](conformance.md)

The wire protocol stays backward-compatible within v1.x. All official SDKs live in this monorepo under `packages/` (Dart/Flutter) and `sdks/` (other stacks) and share one version via `dart run tool/version.dart`.
