# LOGSPY Example App

A complete Flutter demo app showing LOGSPY next to **Dio**, **`package:http`**, **Talker**, and **Sentry Flutter**, with real mini-apps, theme presets, actions, and error/request triggers.

## Run standalone (on-device viewer only)

```bash
flutter run --dart-define=LOGSPY_ENABLED=true
```

Tap the floating **LS** button to open the on-device viewer. Nothing leaves the device.

## Connect to a local LOGSPY server

Start the server (no Docker needed):

```bash
dart pub global activate logspy_cli
logspy server run
```

Then run the example pointing at it:

```bash
flutter run \
  --dart-define=LOGSPY_ENABLED=true \
  --dart-define=LOGSPY_SERVER=127.0.0.1:6752 \
  --dart-define=LOGSPY_PROJECT=shop
```

Open `http://127.0.0.1:6752` in your browser to inspect:
- **Overview**, **Issues**, and **Releases** (enable reports in **Settings → Reports** first)
- **Light / System / Dark** themes and the `⌘K` **Command Palette**
- **Devices** live console, network, flow map, storage, and screenshots

## Try Sentry SDK drop-in mode

Point `sentry_flutter` directly at your LOGSPY server using the Sentry DSN format:

```bash
flutter run \
  --dart-define=LOGSPY_ENABLED=true \
  --dart-define=LOGSPY_SERVER=127.0.0.1:6752 \
  --dart-define=LOGSPY_PROJECT=shop \
  --dart-define=SENTRY_DSN=http://logspy@127.0.0.1:6752/shop
```

Replace `logspy` with `LOGSPY_INGEST_KEY` if ingest auth is enabled on the server.

## What's inside

- **Shop, Feed, Prefs & Lab tabs:** generate console logs, Dio/`http` requests (200/404/500), route transitions, storage writes, and uncaught errors.
- **Looks (`lib/looks/`):** preview light, dark, brand, pill, RTL/Persian, embedded, and custom-tab configurations.
- **Actions (`lib/demo_actions.dart`):** remote actions runnable from the admin panel or `logspy` CLI.
- **Issue report sheet & auto-screenshots:** test attaching screenshots directly to server issues.
