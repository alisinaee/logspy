# Notes for AI agents working on this repo

- This is a pub workspace. Run `flutter pub get` at the root, never inside a package.
- Check work with `dart run melos run analyze`, `dart run melos run test:flutter` and `dart run melos run test:dart`.
- All packages share one version. Never edit `version:` by hand; use `tool/version.dart`.
- Add a line under `## Unreleased` in each changed package's CHANGELOG.md.
- LOGSPY must never throw into the host app, change its requests, or drop another package's handler. Read `docs/integrations.md` before touching hooks in `packages/logspy/lib/src/capture/`.
- The wire format is in `docs/protocol.md`. The server lives in `server/`; do not change the protocol.
- Web code uses `package:web` and `dart:js_interop`, never `dart:html`. Code that needs `dart:io` sits behind a conditional import in `lib/src/platform/`.
- Skills for agents that use LOGSPY in an app are in `skills/`.
