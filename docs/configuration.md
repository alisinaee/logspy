# Configuration

LOGSPY is configured by build flags, which turn it on and point it at a server, and by an optional `LogSpyConfig` in code. The [Admin Panel](admin-panel.md) of the server can change most of them without a new build; what your code limits, it cannot open. To keep all of it on the server, see [Set up with no settings in code](admin-panel.md#set-up-with-no-settings-in-code). This page lists every app-side setting with its default.

## Build flags

Pass them with `--dart-define`. They are read at compile time.

| Flag | Default | Meaning |
| ---- | ------- | ------- |
| `LOGSPY_ENABLED` | `false` | Turns LOGSPY on. |
| `LOGSPY_SERVER` | none | `host[:port]` or `host[:port]/path`. A scheme is optional; `https://` or `wss://` turns TLS on unless `LOGSPY_SSL` says otherwise. Without it LOGSPY runs on the device only. |
| `LOGSPY_PROJECT` | `default` | Groups devices in the panel. |
| `LOGSPY_SSL` | auto | `true` for `https` and `wss`. An explicit `true` or `false` wins over the scheme. Auto: on when `LOGSPY_SERVER` starts with `https://` or `wss://`, or for a web page served over `https`; off elsewhere. |
| `LOGSPY_SECRET` | none | The panel asks for it before it opens the device. |
| `LOGSPY_TITLE` | none | Label in the panel's device list. Default: the app name. |
| `LOGSPY_TRACKING` | `always` | `on-demand`: capture nothing until a tester turns tracking on. See [Track, record and act](remote-control.md). |
| `LOGSPY_KEEP_LAST_RUN` | `false` | `true`: keep the end of each run on the device, so it can be uploaded after a crash. See [Recordings](recordings.md#logs-from-the-last-run). |
| `LOGSPY_INGEST_KEY` | none | Key sent as `X-LogSpy-Key`, for a server that asks for one. |
| `LOGSPY_ALLOW_SCREENSHOT` | `false` | `true`: allow screenshots. |
| `LOGSPY_ALLOW_NETWORK_MOCK` | `false` | `true`: allow `/mock` rules. |
| `LOGSPY_ALLOW_STORAGE_EDIT` | `false` | `true`: allow `/storage set` and `/storage del`. |

LOGSPY is on only when `LOGSPY_ENABLED` is `true`. Without `LOGSPY_SERVER` it runs [on the device only](viewer.md#without-a-server): the viewer works and nothing is sent. LOGSPY 1.3.0 and older stay off without a server.

```bash
flutter run \
  --dart-define=LOGSPY_ENABLED=true \
  --dart-define=LOGSPY_SERVER=192.168.1.20:6752 \
  --dart-define=LOGSPY_PROJECT=checkout-app \
  --dart-define=LOGSPY_TITLE="QA Pixel 8"
```

### Keep the flags in a file

Make a file such as `logspy.json`. Do not commit a real `LOGSPY_SECRET`.

```json
{
  "LOGSPY_ENABLED": true,
  "LOGSPY_SERVER": "192.168.1.20:6752",
  "LOGSPY_PROJECT": "checkout-app",
  "LOGSPY_SSL": false,
  "LOGSPY_TITLE": "QA build"
}
```

```bash
flutter run --dart-define-from-file=logspy.json
```

Use the file for debug, QA and internal builds. Do not pass it to store builds. See [Security](security.md).

## In code

`LogSpy.run` reads the flags itself. Pass a `config` to add the settings that have no flag:

```dart
import 'package:flutter/material.dart';
import 'package:logspy/logspy.dart';

void main() => LogSpy.run(
      () => runApp(const MyApp()),
      config: LogSpyConfig.fromEnvironment(
        timeZone: LogSpyTimeZone.utc,
        theme: LogSpyTheme.dark(accent: const Color(0xFF0EA5E9)),
        capture: const LogSpyCapture(
          ignoreUrls: ['/health'],
          redactHeaders: {...LogSpyCapture.defaultRedactedHeaders, 'x-session'},
          redactBodyKeys: {...LogSpyCapture.defaultRedactedBodyKeys, 'card_number'},
        ),
      ),
    );
```

`LogSpyConfig.fromEnvironment` takes `timeZone`, `theme`, `capture`, `ui`, `keepLastRun`, `remoteControl`, `allowReports`, `allowScreenshot`, `allowNetworkMock` and `allowStorageEdit`. To set the other fields yourself, use the `LogSpyConfig(...)` constructor. `LogSpyConfig.disabled` is a config that keeps LOGSPY off, and `copyWith` returns a changed copy.

### `LogSpyConfig`

| Field | Default | Meaning |
| ----- | ------- | ------- |
| `enabled` | from `LOGSPY_ENABLED` | Master switch. When false LOGSPY adds no hooks, socket or widgets. |
| `server` | from `LOGSPY_SERVER` | `host[:port][/path]`, for example `192.168.1.4:6752`, `logspy.example.com` or `example.com/logspy`. A scheme and trailing slashes are removed; `https://` or `wss://` turns TLS on when `ssl` is `null`. Empty: on the device only. |
| `project` | `default` | Groups devices in the panel's room list. |
| `ssl` | `null` (auto) | `https` and `wss`. When `null`: true when `server` starts with `https://` or `wss://`, or on a web page served over `https`; false elsewhere. |
| `secret` | `null` | Room secret. |
| `ingestKey` | `null` | Key sent as `X-LogSpy-Key`, for a server that asks for one. From `LOGSPY_INGEST_KEY` with `fromEnvironment`. |
| `title` | `null` | Label in the device list. When `null`, LOGSPY uses the app name, and `Flutter app` until the app name is known. |
| `timeZone` | `LogSpyTimeZone.local` | Time zone for times on the device. |
| `theme` | LOGSPY dark | Colours of the on-device UI. |
| `ui` | `null` | Everything else about the on-device UI: button, tabs, menu, texts. See [Customize the UI](customization.md). |
| `capture` | `LogSpyCapture()` | What to record. |
| `showFloatingButton` | `true` | Hide the floating button and open the viewer yourself with `LogSpy.openViewer()`. |
| `tracking` | `LogSpyTracking.always` | `onDemand` captures nothing until a tester turns tracking on, and remembers the choice on the device. |
| `remoteControl` | `true` | Let the panel, the command line and AI agents turn tracking on and off, record, and run the app's actions. When false they can only read. |
| `allowReports` | `true` | Let the server store errors and failed requests of this app as [reports](reports.md). They stay off until an admin switches them on. When false, nothing is ever sent. Needs a LOGSPY newer than 1.2.0. |
| `allowScreenshot` | `false` | Let LOGSPY take screenshots of the app (`/screenshot` and reports). Also set by `LOGSPY_ALLOW_SCREENSHOT`. |
| `allowNetworkMock` | `false` | Let `/mock` rules answer requests of the Dio interceptor and the `http` wrapper. Also set by `LOGSPY_ALLOW_NETWORK_MOCK`. |
| `allowStorageEdit` | `false` | Let `/storage set` and `/storage del` change `SharedPreferences`. Also set by `LOGSPY_ALLOW_STORAGE_EDIT`. |
| `keepLastRun` | `false` | Keep the end of each run on the device; see `LogSpy.lastRun`. While false, anything an earlier run kept is deleted. |

`canConnect` is `true` when `enabled` is true and `server` is not blank.

### `LogSpyCapture`

| Field | Default | Meaning |
| ----- | ------- | ------- |
| `print` | `true` | Capture `print`. Needs `LogSpy.run` or `LogSpy.zoneSpecification`. |
| `debugPrint` | `true` | Capture `debugPrint`, which the framework also uses. When false its text is not recorded at all, not even as a `print` line. |
| `errors` | `true` | Capture `FlutterError.onError` and `PlatformDispatcher.onError`. When false no error entries are recorded. What the app or Flutter prints about an error is console output and follows `print` and `debugPrint`. |
| `network` | `true` | Capture network calls made through LOGSPY's wrappers and add-ons. |
| `ioHttpClient` | `true` | On native platforms, also capture every `dart:io` `HttpClient` (`package:http`, Dio's default adapter, `Image.network`). No effect on web. Needs `network`. |
| `routes` | `true` | Record navigation from the navigator observer. |
| `storage` | `true` | Answer the panel's storage requests with `SharedPreferences` values. |
| `sharedPreferencesAsync` | `false` | Also read `SharedPreferencesAsync` values for the storage view. |
| `performance` | `false` | Record frame times, jank, startup marks and memory, shown with `/perf`. |
| `redactHeaders` | `defaultRedactedHeaders` | Header names to redact, in any case. |
| `maxBodyBytes` | `2097152` (2 MB) | A body up to this size is kept whole. Of a longer text body only the start is kept, of a longer binary or media body only a note. |
| `bodyPreviewBytes` | `204800` (200 KB) | How much of a longer text body is kept, after secrets are hidden. 0 keeps a note only. |
| `urlLimits` | `{}` | A limit of its own for some URLs: `{'/upload': 0, '/report': 10000}`. The first part that the URL contains replaces `maxBodyBytes`; 0 keeps no bodies. |
| `ignoreUrls` | `[]` | Requests whose URL contains any of these strings are skipped. |
| `redactBodyKeys` | `defaultRedactedBodyKeys` | Body fields to redact, in any spelling: JSON at any depth, form fields, WebSocket text messages and stored values. An empty set turns it off. |
| `redactQueryParams` | `defaultRedactedQueryParams` | URL parameters to redact, in any spelling. An empty set turns it off. |
| `redactPatterns` | `defaultRedactPatterns` | Secrets to find by their shape in every text. An empty set turns them off. See [Text patterns](security.md#text-patterns). |
| `consoleRedactor` | `null` | Your own function. It runs last on every console text. |
| `redactor` | `null` | Your own function. It runs last on every recorded body and WebSocket text message. |

`LogSpyCapture.defaultRedactedHeaders` is `authorization`, `proxy-authorization`, `cookie`, `set-cookie`, `x-api-key`, `x-auth-token`, `x-access-token`, `x-csrf-token`, `x-xsrf-token`, `x-session-token`, `x-session-id` and `x-logspy-key`. Names are matched without regard to case. Redacted values are sent as `<redacted>`.

`LogSpyCapture.defaultRedactedBodyKeys` is `password`, `passwd`, `pwd`, `new_password`, `old_password`, `current_password`, `confirm_password`, `secret`, `client_secret`, `client_assertion`, `private_key`, `authorization`, `cookie`, `set_cookie`, `jwt`, `bearer_token`, `access_token`, `refresh_token`, `id_token`, `auth_token`, `session_id`, `session_token`, `csrf_token`, `xsrf_token`, `token`, `api_key`, `apikey`, `otp`, `pin`, `cvv` and `cvv2`. `defaultRedactedQueryParams` is the same list. Case, `_` and `-` do not count, so `accessToken` and `ACCESS-TOKEN` are covered by `access_token`. `defaultRedactPatterns` is `jwt`, `authScheme`, `namedValue`, `urlUserinfo` and `card`.

The server can add names, patterns and ignored URLs, lower the byte limits and turn channels off; see [The server's privacy policy](security.md#the-servers-privacy-policy). Redaction changes only LOGSPY's copy. Your app's own requests and responses are never changed, unless you set `allowNetworkMock: true`. [Security](security.md#redaction) lists what is not covered.

### Memory limits

LOGSPY keeps what it captures in memory, within fixed limits. The oldest items go first and the newest is always kept.

| Kept for | Limit |
| -------- | ----- |
| Viewer console | 2000 lines; errors are also kept apart, up to 500 |
| Viewer network | 1000 requests, and about 24 MB of request and response bodies |
| Viewer routes | 500 steps |
| Panel that connects later | 5000 messages, and about 24 MB of their text; page steps and errors are then kept apart, up to 500 and about 4 MB |

One boxed block of `print` lines (`┌` to `└`) is sent early when it reaches 2000 lines or 200 KB, or one second after its first line.

## Time zones

`timeZone` changes the times that LOGSPY prints on the device: in the viewer, in exported file names and in recordings. The panel shows its own times.

| Value | Meaning |
| ----- | ------- |
| `LogSpyTimeZone.local` | The device's time zone. The default. |
| `LogSpyTimeZone.utc` | UTC. |
| `LogSpyTimeZone.fixed(offset, label)` | Any fixed offset, for example `LogSpyTimeZone.fixed(Duration(hours: 5, minutes: 30), 'IST')`. |

A fixed zone does not follow daylight saving. Use `local` if you need that.

## Theme

The on-device UI has its own dark theme and needs nothing from your app's theme. Change the accent colour:

```dart
theme: LogSpyTheme.dark(accent: const Color(0xFF0EA5E9)),
```

`LogSpyTheme.dark` takes an optional `accent` and an optional `accentText`. When you give only `accent`, the text accent is a lighter mix of it.

There is a light theme too, and one that follows your app. See [Customize the UI](customization.md).

## Runtime API

```dart
LogSpy.log('Checkout', level: LogSpyLevel.info, data: cart.toJson(), tag: 'cart');
LogSpy.isEnabled;     // is LOGSPY running?
LogSpy.connection;    // ValueListenable<LogSpyConnection>
LogSpy.debugLink;     // the panel link for this device, or null
LogSpy.openViewer();  // open the on-device viewer
LogSpy.pause();       // stop recording, for example on a card screen
LogSpy.resume();
LogSpy.identify('u_82', traits: {'plan': 'pro'}); // who uses this device
LogSpy.addAction('Clear cache', () => cache.clear()); // a button for testers
LogSpy.startRecording();
LogSpy.version;       // the LOGSPY version
```

| Member | Notes |
| ------ | ----- |
| `LogSpy.run(body, {config, onError})` | Runs `body` with LOGSPY. When LOGSPY is off it only calls `body`. If `body` throws, `onError` gets the error and the future completes normally; without `onError` the future completes with the error. |
| `LogSpy.init({config})` | Starts LOGSPY without running anything, for apps with their own zone. |
| `LogSpy.zoneSpecification` | Zone specification that captures `print`. `null` when off. |
| `LogSpy.overlay` | `MaterialApp.builder`: floating button and viewer. |
| `LogSpy.wrapBuilder(builder)` | Puts the overlay on top of an existing builder. |
| `LogSpy.navigatorObserver` | Observer for the root navigator. |
| `LogSpy.createNavigatorObserver()` | A new observer for each nested navigator. |
| `LogSpy.log(message, {level, data, tag, stackTrace})` | Sends a line. `data` can be any value. Maps and lists expand in the panel. |
| `LogSpy.isEnabled` | Whether LOGSPY is running. |
| `LogSpy.connection` | `LogSpyConnection.off`, `connecting`, `online` or `offline`. |
| `LogSpy.debugLink` | The panel link, once the room exists. It stays the same when the app restarts, for 24 hours. With a room secret it opens the device list, which asks for the secret. |
| `LogSpy.openViewer()` | Needs `LogSpy.overlay` in the widget tree. |
| `LogSpy.pause()`, `LogSpy.resume()` | Stop and restart capture. The panel cannot undo a pause. |
| `LogSpy.tracking` | `ValueListenable<bool>`: is this device tracked? |
| `LogSpy.startTracking()`, `LogSpy.stopTracking()` | The same switch the panel has. |
| `LogSpy.identify(userId, {traits})` | Shows who uses the device. `null` forgets. |
| `LogSpy.addAction(name, run)`, `LogSpy.removeAction(name)` | Actions testers can run. |
| `LogSpy.recording` | `ValueListenable<bool>`: is a recording running? |
| `LogSpy.startRecording()`, `LogSpy.cancelRecording()` | Start a recording, or end it without uploading. |
| `LogSpy.saveRecording({note, title})` | Uploads the recording and returns how many items it had. Throws when the upload fails. |
| `LogSpy.lastRun` | What the previous run left, or `null`. Needs `keepLastRun`. |
| `LogSpy.uploadLastRun({note, title})`, `LogSpy.discardLastRun()` | Upload it as a recording, or delete it. |

`LogSpyLevel` has `debug`, `log`, `info`, `warn` and `error`.

When LOGSPY is off, every member does nothing and costs nothing. [Track, record and act](remote-control.md) explains tracking, recording and actions.

`LogSpy.pause()` stops console lines, errors, requests and route steps from being recorded and sent, and stops answers to the panel's storage requests. A request that was already running is marked finished, without its response headers or body. It does not remove what was already recorded.
