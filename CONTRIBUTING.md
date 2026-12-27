# Contributing to LOGSPY

Thanks for helping. This page says how the repo works and what a pull request needs.

## Set up

```bash
fvm use            # or install the Flutter version in .fvmrc
flutter pub get    # resolves the whole workspace
dart run melos run analyze
dart run melos run test:flutter
```

The repo is a pub workspace: the 15 packages in `packages/` (`logspy_core`, `logspy`, `logspy_dio`, `logspy_talker`, `logspy_logger`, `logspy_logging`, `logspy_bloc`, `logspy_riverpod`, `logspy_graphql`, `logspy_grpc`, `logspy_chopper`, `logspy_hive`, `logspy_drift`, `logspy_mcp`, `logspy_cli`) and `example/`.

## Rules for every change

1. **LOGSPY never gets in the app's way.** No code path may throw into the host app, block the UI thread for long, change a request, or replace a handler without calling the one that was there before.
2. **Changelog in the same pull request.** Add a line under `## Unreleased` in the `CHANGELOG.md` of each package you changed.
3. **Breaking changes** get a **Breaking** label in the changelog and a section in `MIGRATION.md`.
4. **Docs.** Every public symbol has a dartdoc comment. Update `docs/` when behaviour changes.
5. **Tests.** New behaviour comes with a test. Hook and coexistence changes need a test with LOGSPY set up first and one with it set up second.

## Versions

All packages share one version. Do not change versions in a feature pull request. A release runs:

```bash
dart run tool/version.dart set 1.1.0
dart run tool/version.dart check
```

then a tag `v1.1.0` publishes every package after the owner approves the run.
