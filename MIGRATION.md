# Migration guide

Breaking changes between LOGSPY versions, newest first. After `1.0.0` they only come with a new major version.

How this file is kept (see [docs/versioning.md](docs/versioning.md)):

- A breaking change goes under `## Unreleased` in the same pull request as the change. It is also marked **Breaking** in the changelog of each package it touches.
- A release renames `## Unreleased` to `## <version>` (for example `## 2.0.0`) and adds a new empty `## Unreleased` above it.
- Each entry says what changed, who is affected, and the exact edit to make, with before and after code.

## Unreleased

## 1.2.0

Nothing breaks. Two things look different after you upgrade:

- **Passwords and tokens in bodies and URLs now show as `<redacted>`.** To see them again in a local build, pass empty sets: `LogSpyCapture(redactBodyKeys: {}, redactQueryParams: {})`.
- **People who can open your panel can now turn tracking on and off and start recordings.** To keep the panel read-only, pass `remoteControl: false` to `LogSpyConfig` or `LogSpyConfig.fromEnvironment`.

## 1.0.0

From `1.0.0-beta.1`. Most apps change nothing: `flutter pub upgrade logspy` is enough, because `^1.0.0-beta.1` already accepts `1.0.0`.

**Everyone who ran `logspy:setup` on an app that allows all plain `http` traffic.** If your `ios/Runner/Info.plist` or `macos/Runner/Info.plist` has both of these under `NSAppTransportSecurity`, delete the second one. The two together make iOS and macOS ignore the first and block your app's own `http` requests. Setup no longer adds it in this case.

```xml
<key>NSAllowsArbitraryLoads</key>
<true/>
<key>NSAllowsLocalNetworking</key>  <!-- delete this key -->
<true/>                             <!-- and its value -->
```

**Apps that write the server as `https://…` or `wss://…`.** LOGSPY now connects with TLS. If your server really has no TLS, write `host:port` without a scheme, or set `LOGSPY_SSL=false`.

**Add-on packages that use `package:logspy/integration.dart`.** `LogSpyIntegration.log` has no `fromTalker` any more. Pass the add-on's name:

```dart
// before
LogSpyIntegration.log(level: level, parts: parts, fromTalker: true);
// after
LogSpyIntegration.log(level: level, parts: parts, source: 'talker');
```

`LogSpyNetworkCall.entry` is internal. Use the call's `requestBody`, `headers`, `complete` and `fail` methods.

**Dart code that imports `package:logspy_mcp/logspy_mcp.dart`.** Only `run` and `buildParser` are exported now. The command line is unchanged.

## From a JavaScript web-page debugger (Flutter web only) to LOGSPY

If your Flutter web app loads a JavaScript debugger script in the page, LOGSPY replaces it and also covers Android, iOS and desktop:

1. Remove the code that adds the debugger's `<script>` tags, and any helper scripts you serve with it from `web/`.
2. `flutter pub add logspy` and `dart run logspy:setup`.
3. Wrap `main` in `LogSpy.run` and add `LogSpy.overlay` as the `MaterialApp.builder`.
4. Replace the build flags that switched the old debugger on with `LOGSPY_ENABLED=true`, `LOGSPY_SERVER` and, if you group devices, `LOGSPY_PROJECT`. See [docs/configuration.md](docs/configuration.md).

Run the LOGSPY server (see [docs/getting-started.md](docs/getting-started.md)) in place of the old one.
