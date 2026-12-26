# Troubleshooting

Start with `dart run logspy:doctor --server <host:port>`. This page lists each common problem with the line `doctor` prints for it, and the fix.

## Read the doctor output

```bash
dart run logspy:doctor --server 192.168.1.20:6752
```

Options: `--server host:port` (or the `LOGSPY_SERVER` environment variable), `--ssl`, `--project-dir <folder>`, `--origin <url>` (the web origin to test CORS with; default `http://localhost:8080`).

A good run looks like this:

```text
✓ Server address: 192.168.1.20:6752
✓ Server answers at http://192.168.1.20:6752/api/v1/room/list
✓ WebSocket connects and the server sends "connect"
✓ CORS allows http://localhost:8080
✓ Platform files and project setup are in place
✓ logspy 1.1.0 is installed

All checks passed.
```

Each failure prints `✗`, then an indented `Fix:` line. The last line says `N check(s) failed.` The exit code is `0` when all checks pass, `1` when any fails, and `64` for bad arguments.

`doctor` checks the server, your platform files and your lock file. It cannot see the build flags of a running app. When every line passes and nothing arrives, check the flags first.

## Nothing in the panel

Both flags must be set: `LOGSPY_ENABLED=true` and `LOGSPY_SERVER=host:port`. If the LOGSPY sheet on the device says **On this device only**, the server address is missing. Then do a **full restart**. Flags are read at compile time, so hot reload and hot restart do not apply them.

`doctor` shows no failure for a missing flag. To confirm, call `LogSpy.isEnabled` in your app, or open the on-device viewer: with LOGSPY off there is no floating button.

If the app runs but the System tab, in the viewer, says:

```text
Flutter never started (no runApp within 60 s). LOGSPY stays idle.
```

the app never reached `runApp` in 60 seconds. Check that `main` really starts the app.

## The panel shows "Not tracking"

The device is connected, but it captures nothing until tracking is on. Turn on the switch on the device's card, or run `logspy track on <device>`. This is how a build with `LOGSPY_TRACKING=on-demand` starts. The device remembers the choice.

## The panel has no switch or Record button for a device

The app uses LOGSPY 1.0 or earlier, or sets `remoteControl: false`. Update the package, or see [Who is in charge](remote-control.md#who-is-in-charge).

## My change does not reach the app

The [settings](admin-panel.md) were saved but the app behaves as before. Open the device in the panel and type `/settings` in its console: it shows the version in use, the overrides and what was left out.

| What you see | Cause and fix |
| --- | --- |
| `/settings` is an unknown command, or the device has no `settings` tag | The app has LOGSPY 1.1.x or older, which does not read settings. Update it and rebuild. |
| An old version | The device is not connected, or it cannot reach `GET /api/v1/settings?project=<name>`. It then uses the settings it saved last. Check the proxy, and on the web the [CORS rules](#web-cors-error). Run `logspy settings push <device>`. |
| The right version, but a switch is still off | The app's code turned it off, or set `remoteControl: false`, or the global settings or the project override turned it off. The panel cannot open what the code closed. |
| The right version, but another value | A project override wins. Check `logspy settings get --project <name>`, and that the name is exactly the app's `LOGSPY_PROJECT` (`default` when unset). |
| The tracking mode did not change | An `on-demand` app stays on-demand, and a choice a tester saved on the device wins. |
| `Trying a draft on top of them.` | A trial is active. Run `logspy settings try <device> --stop`. |
| `Not valid, left out: ...` | The device did not take those keys. Check them in the [Settings reference](settings-reference.md). |
| Old lines are still there | A switch or limit stops new items; it does not remove what was captured. |
| `dart:io` requests are still missing after `capture.ioHttpClient` was turned back on | It reaches `HttpClient` objects made after that. Restart the app. |

## No issues in the panel

Reports are off until you turn them on, and only an app with a LOGSPY newer than 1.2.0 sends them. Tracking that is paused or off, `allowReports: false` and `capture` switches also stop them. See [When nothing arrives](reports.md#when-nothing-arrives).

## Phone cannot reach the server

`doctor` prints:

```text
✗ Server did not answer /api/v1/room/list with JSON success within 5 s
  Fix: start the LOGSPY server, check host and port, and use --ssl or https:// only if the server speaks https
```

- Use the computer's LAN address, not `localhost`. See [Getting started](getting-started.md#find-your-computers-lan-ip).
- On the Android emulator use `10.0.2.2`.
- The phone and computer need the same Wi-Fi, without "client isolation".
- Started it with `logspy server run`? Its terminal must stay open. If the firewall asked about it, allow connections.
- With Docker, check the container: `docker ps` shows `logspy` and `0.0.0.0:6752->6752/tcp`.
- Open `http://<ip>:6752/api/v1/room/list` in the phone's browser. You should see JSON.

If you passed no server, `doctor` skips the server checks and says so:

```text
! No server address given, so the server was not checked
  LOGSPY shows its logs on the device only. To check a server, pass --server host:port or set LOGSPY_SERVER
```

For a bad address:

```text
✗ Server address is not valid
  Fix: pass --server host:port or set LOGSPY_SERVER, for example 192.168.1.4:6752
```

## The socket does not connect

```text
✗ WebSocket check failed: <reason>
  Fix: make sure the server allows WebSocket upgrades on /api/v1/ws and any proxy forwards them
```

`<reason>` is one of `room/create answered <status>`, `room/create did not return data.address`, `no "connect" frame within 5 s`, `the socket closed before a "connect" frame`, or the name of the error. Behind nginx or another proxy, forward the `Upgrade` and `Connection` headers.

In the app, the System tab ends with LOGSPY's own messages. Look for `Could not connect to <server>: ...`, `Socket closed by the server` or `No answer from the server for 10 s`. LOGSPY retries every 2 s, then 3 s, 4.5 s and so on, up to 30 s. It retries at once when the app returns to the foreground.

## Android: cleartext not permitted

`doctor` prints:

```text
✗ Platform files or project setup are missing:
    + android/app/src/debug/AndroidManifest.xml: add usesCleartextTraffic="true" (debug builds only)
  Fix: run dart run logspy:setup
```

Run `dart run logspy:setup`. It allows plain `http` in debug and profile builds only. The line starts with `create file with` when the manifest does not exist yet. Another possible line is `android/app/src/main/AndroidManifest.xml: add INTERNET permission`.

## iOS: nothing on a real device

```text
✗ Platform files or project setup are missing:
    + ios/Runner/Info.plist: add NSLocalNetworkUsageDescription
  Fix: run dart run logspy:setup
```

`setup` adds the usage text. Then allow **Local Network** for the app in Settings, Privacy. If you pass a named host, `setup` also adds `ios/Runner/Info.plist: add NSExceptionDomains > <host> (allow plain http)`. See [Platforms](platforms.md#ios).

## macOS: connection refused at once

```text
✗ Platform files or project setup are missing:
    + macos/Runner/DebugProfile.entitlements: add com.apple.security.network.client
  Fix: run dart run logspy:setup
```

The sandbox needs `com.apple.security.network.client`. `setup` adds it to both entitlement files. Do a full rebuild.

## Web: mixed content

An `https` page cannot talk to a plain `http` server. `doctor` shows the same room-list failure as above when it tries `http` against an `https` server:

```text
✗ Server did not answer /api/v1/room/list with JSON success within 5 s
```

Run `doctor` again with `--ssl`. In the app, set `LOGSPY_SSL=true` and put TLS on the server. For a web page served over `https`, LOGSPY already chooses `https` and `wss` when `LOGSPY_SSL` is not set.

## Web: CORS error

```text
✗ CORS check failed: no Access-Control-Allow-Origin header
  Fix: for LOGSPY on web, make the server send Access-Control-Allow-Origin: * (or http://localhost:8080)
```

When the header exists but does not match, the first line reads `CORS check failed: Access-Control-Allow-Origin is "<value>"`. Test your own page with `--origin`:

```bash
dart run logspy:doctor --server 192.168.1.20:6752 --origin https://your-page.example
```

## Platform files or project setup are missing

This is the summary line for every platform and project item. The indented lines say what is missing. For the project, they look like this:

```text
    ! pubspec.yaml does not list logspy. Run: flutter pub add logspy
    ! lib/main.dart does not start LOGSPY. Add these lines:
```

`doctor` looks for `LogSpy.run` or `LogSpy.init` in `lib/main.dart`. If you start LOGSPY from another file, this line fails even though everything works. Ignore it, or call `LogSpy.run` in `main.dart`.

When the folder is wrong:

```text
✗ Folder not found: <dir>
  Fix: run this in your Flutter app folder or pass --project-dir
```

## logspy is not installed

```text
✗ logspy is not in pubspec.lock
  Fix: run flutter pub add logspy, then flutter pub get
```

`doctor` looks for `pubspec.lock` in the project folder and up to seven folders above it.

## Requests are missing

`doctor` has no line for this. Check:

- Requests to the LOGSPY server itself are skipped, and so is any URL that contains a string in `ignoreUrls`.
- On the web there is no `dart:io` capture. Use Dio with `logspy_dio`, or wrap your client in `LogSpyHttpClient`.
- Add `LogSpyDioInterceptor` **last**.
- `LogSpy.pause()` stops capture until `LogSpy.resume()`.

## Every Talker line twice

Attach once with `LogSpyTalker.attach(talker)`, and do not print Talker logs yourself in a second way. LOGSPY drops Talker's printed copy only when the same line also arrives through the stream.

## Errors stop arriving after a crash reporter starts

A crash reporter replaced `FlutterError.onError` or `PlatformDispatcher.onError`. LOGSPY re-checks after the first frame and again five seconds later, and writes this to the System tab:

```text
FlutterError.onError was replaced after LOGSPY started (for example by Crashlytics). LOGSPY wrapped the new handler so both still run.
```

Start the reporter before `runApp`, inside `LogSpy.run`, or chain the old handler yourself. See [Integrations](integrations.md#crashlytics).

## pub get fails

If `flutter pub get` fails when adding LOGSPY:

- **SDK version mismatch**: `logspy`, `logspy_dio`, and `logspy_talker` require Flutter `>=3.27.0` (Dart `>=3.6.0`). `logspy_cli` and `logspy_mcp` require Dart `>=3.7.0` (required by `dart_mcp`).
- **Installing CLI or MCP tools**: install `logspy_cli` and `logspy_mcp` globally with `dart pub global activate logspy_cli` or `dart pub global activate logspy_mcp` rather than adding them to a Flutter app's `dev_dependencies`. That avoids conflicts with your app's Dart SDK constraint or dependencies such as `web_socket_channel` and `http`.
- **`Found no workspace root` (`resolution: workspace`)**: do not copy `resolution: workspace` from this monorepo's package `pubspec.yaml` files into a standalone app.
- **Dependency version conflict**: if an app still pins an older major version of a shared package (such as `web_socket_channel`, `share_plus`, `package_info_plus`, `device_info_plus`, `web`, `http`, `shared_preferences`, or `dio`), upgrade to the latest compatible `logspy` release, which supports wider dependency ranges, or upgrade the conflicting package.

## Still stuck

Open the viewer's System tab and read LOGSPY's own messages at the end. They say what it tried and what failed. Then open an issue with the `doctor` output and those messages.
