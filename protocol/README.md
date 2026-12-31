# LOGSPY Protocol v1

This folder holds the cross-language conformance contract for every SDK that connects to `logspy-server` (Flutter/Dart, JS/TS, React Native, Swift, Android, Python, Go, and .NET).

- Human-readable wire specification: [../docs/protocol.md](../docs/protocol.md)
- Implementation & verification checklist: [conformance.md](conformance.md)

The wire protocol stays backward-compatible within v1.x. All official SDKs live in this monorepo under `packages/` (Dart/Flutter) and `sdks/` (other stacks) and version independently:

- Flutter/Dart (`packages/*`): `v*` tags (`dart run tool/version.dart set <version>`)
- JS/TS (`sdks/js/*`): `js-v*` tags (`dart run tool/version.dart set-sdk js <version>`)
- Swift (`sdks/swift`): `swift-v*` tags (`dart run tool/version.dart set-sdk swift <version>`)
- Python (`sdks/python`): `python-v*` tags (`dart run tool/version.dart set-sdk python <version>`)
- Go (`sdks/go`): `sdks/go/v*` tags (`dart run tool/version.dart set-sdk go <version>`)
- .NET (`sdks/dotnet`): `dotnet-v*` tags (`dart run tool/version.dart set-sdk dotnet <version>`)
