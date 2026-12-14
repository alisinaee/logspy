# Migration guide

Breaking changes between LOGSPY versions, newest first. During the beta, read this before you move to a new beta.

How this file is kept (see [docs/versioning.md](docs/versioning.md)):

- A breaking change goes under `## Unreleased` in the same pull request as the change. It is also marked **Breaking** in the changelog of each package it touches.
- A release renames `## Unreleased` to `## <version>` (for example `## 1.0.0-beta.2`) and adds a new empty `## Unreleased` above it.
- Each entry says what changed, who is affected, and the exact edit to make, with before and after code.

## Unreleased

No breaking changes yet.

## From a JavaScript web-page debugger (Flutter web only) to LOGSPY

If your Flutter web app loads a JavaScript debugger script in the page, LOGSPY replaces it and also covers Android, iOS and desktop:

1. Remove the code that adds the debugger's `<script>` tags, and any helper scripts you serve with it from `web/`.
2. `flutter pub add logspy` and `dart run logspy:setup`.
3. Wrap `main` in `LogSpy.run` and add `LogSpy.overlay` as the `MaterialApp.builder`.
4. Replace the build flags that switched the old debugger on with `LOGSPY_ENABLED=true`, `LOGSPY_SERVER` and, if you group devices, `LOGSPY_PROJECT`. See [docs/configuration.md](docs/configuration.md).

Run the LOGSPY server (see [docs/getting-started.md](docs/getting-started.md)) in place of the old one.
