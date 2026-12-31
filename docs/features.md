# Features at a glance

Every main feature, with a short clip of the real thing. Try them yourself in the [guided tour](https://alisinaee.github.io/logspy/play.html?device=iphone&tour=1).

## See what the app does

### Console

`print`, `debugPrint`, `LogSpy.log` and Talker lines arrive in the panel while the app runs. Maps and lists expand.

![Log lines arriving in the panel, with a map opened](assets/features/console.gif)

[Logging API](configuration.md#runtime-api)

### Network

Every request with its headers, bodies, timing and status. Copy one as cURL, or export all as HAR. WebSocket messages show too.

![A failed request opened in the panel and copied as cURL](assets/features/network.gif)

[Dio, http and WebSockets](integrations.md)

### Errors

Flutter errors and uncaught errors, with stack traces. Sentry and Crashlytics still get theirs.

![An uncaught error with its stack trace in the panel](assets/features/errors.gif)

### Screens

The **Routes** tab draws the user's path through the app as a map: each page, dialog and sheet, with its times, requests and errors. Click a screen, a request or an error to open it in its own tab.

- **Minimap:** drag it to move around a long session. On a phone, press **Minimap** to show it.
- **Filters:** show only errors, failed requests or dialogs, or search by screen, request or error.
- **Replay:** play the session step by step, at the speed you choose.
- **List:** the same steps as a plain list.

The map needs a LOGSPY server 1.4.0 or newer. The app needs no change.

![The user flow map with its minimap in the panel](assets/flow-map.png)

### Storage and system

The app's `SharedPreferences` values, and the device, OS, app version and screen.

![Stored values in the panel](assets/features/storage.gif)

## Work with many devices

### All devices in one list

See who uses each device, and switch log tracking on only where you need it.

![Many devices in the panel, with tracking switched on for some of them](assets/features/many-devices.gif)

[Track, record and act](remote-control.md)

### Tracking on demand

A device can stay silent until a tester switches it on. The device remembers the choice after a restart.

![A device starting to send logs after its Tracking switch is turned on](assets/features/remote-control.gif)

### Recordings

There are two ways to send a bug to your team:

- **Upload from the phone:** tap the **LS** button, then **Upload logs**, write a note and upload. The device already has its latest logs, so nothing has to be started before the bug.
- **Record a bug:** start a recording, reproduce the bug, save it with a note.

The team replays it later in the panel, even when the device is off, and can play it step by step on the [flow map](#screens). LOGSPY can also keep the logs of a run that crashed.

![A recording started, saved with a note and opened again](assets/features/recording.gif)

[Recordings](recordings.md)

### Actions

Give testers buttons for your app: clear the cache, open a page, switch an account.

![An action run from the panel, and its answer](assets/features/actions.gif)

[Add an action](remote-control.md#run-actions-in-the-app)

## On the phone

### Viewer

The floating button opens the same logs on the device itself, with search, filters, copy and export. No laptop needed.

![The on-device viewer with its tabs](assets/features/viewer.gif)

[On-device viewer](viewer.md)

### Your own look

Colours, light or dark, texts and languages, the button, extra tabs and menu items. Or hide it all and open it your way.

![The same viewer in several looks](assets/features/customize.gif)

[Customize the UI](customization.md)

## See what broke

### Issues & Releases

Switch reports on and the server keeps errors and failed requests, grouped into issues with their **In-App / Full** stack trace inspector, custom tags, versions, devices, auto-screenshots, and vertical breadcrumb timeline. Search with structured tokens (`is:regressed`, `os:iOS`, `version:2.4.1`, `user:42`, `tag:env:prod`), save custom views, merge duplicate issues, and resolve in the current version so old builds don't reopen fixed bugs. The **Releases** page tracks crash volume and new issues per version. [Reports](reports.md)

### Spike alerts & Sentry SDK drop-in

Send Slack, Discord, Telegram, or HMAC-signed webhook alerts on new issues, regressions, uploaded recordings, and event spike thresholds (`issue.threshold`). Any app using an official Sentry SDK can also point its DSN directly at your LOGSPY server (`/api/:project/envelope/` and `/api/:project/store/`). [Sentry DSN setup](integrations.md#using-logspy-as-a-drop-in-sentry-dsn)

### Light & Dark panel with `⌘K`

A modern minimal admin panel with **Light**, **System**, and **Dark** themes, a global Project Switcher, a `⌘K` Command Palette, grouped Settings sub-navigation, and Grid/List device views. [Admin Panel](admin-panel.md)

## Change settings from the server

### Settings page

Change what connected apps capture, hide and show without a new build, for all of them or for one project, with history and rollback. What the app's own code limits, the panel cannot open. [Admin Panel](admin-panel.md)

### LOGSPY Lab

See what a device would send under draft settings, without a phone, and try a draft on one device. [LOGSPY Lab](lab.md)

## From the terminal and from AI agents

### Command line

Read, control and wait for devices from a terminal or a script.

![The logspy command finding a device, recording and writing a report](assets/features/cli.gif)

[Command line](cli.md)

### AI agents

Claude Code, Codex and Cursor can find a bug on a real device and write the report. They only read, unless you allow more.

![An AI agent finding an error on a device and saving a recording](assets/features/ai-agents.gif)

[AI agents](agents.md)

## Always

- **Off unless you turn it on.** Without the build flags there are no hooks, no socket and no button.
- **Secrets are hidden.** Passwords, tokens, auth headers and card numbers are replaced on the device, before anything is sent, also in console lines. The server can add rules for every device. [What is covered](security.md#redaction)
- **Long bodies are cut, not lost.** Of a text body over 2 MB you see the first 200 KB and how big it was. [Limits](configuration.md#logspycapture)
- **Reports are opt-in.** Nothing is stored about errors until an admin switches it on.
- **Your server only.** You run it. LOGSPY has no analytics and no cloud.
- **Six platforms.** Android, iOS, web, macOS, Windows and Linux.
