# Getting started

This page takes a Flutter app from nothing to live logs in the LOGSPY panel. It needs a server, the package, three lines of code and two run flags.

Just want to look first? Skip step 1, do steps 2 to 4, and run `flutter run --dart-define=LOGSPY_ENABLED=true`. The logs are then [on the device only](viewer.md#without-a-server), behind the floating button. This needs a LOGSPY newer than 1.3.0.

![LOGSPY end-to-end architecture: Flutter app hooks, server on port 6752, web panel, CLI, and AI agents](assets/architecture.svg)

## 1. Run a server

The server relays messages between the app and the panel in your browser. It also stores recordings that devices upload. Run it on a machine the phone can reach. Your laptop is fine.

```bash
dart pub global activate logspy_cli
logspy server run
```

It downloads the server for your system once, checks it and runs it until you press Ctrl+C. It prints the address of the panel, and the `flutter run` command with your computer's address in it. See [the server without Docker](cli.md#run-a-server). This needs a `logspy_cli` newer than 1.3.0.

With Docker, for a server that keeps running:

```bash
docker run -d --restart=always -p 6752:6752 --name logspy ghcr.io/alisinaee/logspy-server:latest
```

The LOGSPY server shows everything LOGSPY sends, with Flutter device icons, a System tab and app storage. To build it yourself, see [the server folder](https://github.com/alisinaee/logspy/tree/main/server). The port is `6752`.

Open `http://localhost:6752` on the server machine. You should see the panel with an empty device list.

## 2. Add the package

```bash
flutter pub add logspy
```

Or edit `pubspec.yaml` by hand:

```yaml
dependencies:
  logspy: ^1.3.0
```

## 3. Let setup fix the platform files

```bash
dart run logspy:setup --server 192.168.1.20:6752
```

It prints what it found for each platform, asks `Apply these changes? [y/N]`, and writes only after you answer `y`. A second run changes nothing.

| Option | Meaning |
| ------ | ------- |
| `--server host:port` | Your server. Also read from the `LOGSPY_SERVER` environment variable. Needed only for the iOS exception and the final `Run:` line. |
| `--ssl` | The server speaks `https` and `wss`. An address that starts with `https://` does the same. |
| `--yes`, `-y` | Apply without asking. |
| `--check` | Report only. Exit code 1 if anything is missing. Good for CI. |
| `--project-dir <folder>` | The Flutter app folder. Default: the current folder. |

Exit codes: `0` all good, `1` something is missing or you answered no, `64` bad arguments. With no terminal and no `--yes`, setup writes nothing and tells you so.

See [Platforms](platforms.md) for what each change does.

## 4. Add three lines

```dart
import 'package:logspy/logspy.dart';

void main() => LogSpy.run(() => runApp(const MyApp()));

// In MyApp:
MaterialApp(
  builder: LogSpy.overlay,                        // floating button and viewer
  navigatorObservers: [LogSpy.navigatorObserver], // navigation timeline
  // ...
);
```

Your app already uses `runZonedGuarded`, a `builder`, go_router or Sentry? See [Integrations](integrations.md).

## 5. Run with LOGSPY on

```bash
flutter run \
  --dart-define=LOGSPY_ENABLED=true \
  --dart-define=LOGSPY_SERVER=192.168.1.20:6752
```

Without `LOGSPY_ENABLED=true` LOGSPY is off. It adds no hooks, opens no socket and shows no button. Without `LOGSPY_SERVER` it runs on the device only.

`LOGSPY_SERVER` is `host[:port]`, or `host[:port]/path` for a server behind a reverse-proxy path. A scheme is optional and stripped; add `https://` (or `wss://`) in front to turn TLS on unless `LOGSPY_SSL` says otherwise.

### Which address to use

| Where the app runs | Server address |
| ------------------ | -------------- |
| Real phone or tablet | Your computer's LAN IP, for example `192.168.1.20:6752`. Never `localhost`. |
| Android emulator | `10.0.2.2:6752` (the emulator's name for your computer). |
| iOS simulator | `localhost:6752` (the simulator shares your computer's network). |
| macOS, Windows or Linux desktop app on the server machine | `localhost:6752`. |
| Web app on the server machine | `localhost:6752`. |

### Find your computer's LAN IP

macOS (Wi-Fi is usually `en0`; try `en1` if it prints nothing):

```bash
ipconfig getifaddr en0
```

Windows (PowerShell or Command Prompt). Look for `IPv4 Address` under your Wi-Fi or Ethernet adapter:

```bash
ipconfig
```

Linux:

```bash
hostname -I
```

The phone and the computer must be on the same network. Guest Wi-Fi with "client isolation" blocks the connection.

## 6. Open the panel

Open `http://192.168.1.20:6752` in a browser. Pick your device in the list. Logs, errors and requests appear as they happen. Messages sent before you opened the device are flushed to the panel as soon as you open it.

![The LOGSPY web panel showing a device's live console with logs, warnings and errors](assets/panel-console.png)

![The LOGSPY web panel Devices list showing fleet search, tracking switches and recording controls](assets/panel-devices.png)

![The LOGSPY web panel Network tab showing captured HTTP requests, status codes and timing](assets/panel-network.png)

On the device, tap the floating button and choose **Copy debug link** to get a direct link to that device. The link stays the same when the app restarts, for 24 hours. With a room secret it opens the device list, which asks for the secret.

A tester can also send the logs with no panel open: **LS** button, then **Upload logs**. See [Recordings](recordings.md#in-short).

To change what the app captures, hides and shows without a new build, open `/#/settings`. See [Admin Panel](admin-panel.md).

To keep errors on the server after a device disconnects, open **Overview** and press **Turn on reports**. It needs a panel password, a newer server and a LOGSPY newer than 1.2.0 in the app. See [Reports](reports.md).

## 7. Check everything

```bash
dart run logspy:doctor --server 192.168.1.20:6752
```

It checks the server, the WebSocket, CORS (for web) and your platform files, and prints a `Fix:` line for each failure. See [Troubleshooting](troubleshooting.md).

Next: [Platforms](platforms.md), [Configuration](configuration.md).
