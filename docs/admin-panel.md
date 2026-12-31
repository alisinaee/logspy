# Admin Panel

The admin panel is the web page of your LOGSPY server. Open `http://<host:port>` in a browser. It shows what is broken, which devices are connected, and changes what apps do, without a new build.

Overview, Issues and reports need a newer server than 1.2.0, and reports need an app with a LOGSPY newer than 1.2.0. The settings are available since 1.2.0; apps with LOGSPY 1.1.x or older do not read them.

- [The pages](#the-pages)
- [What to do first](#what-to-do-first)
- [Settings](#settings)
- [Set up with no settings in code](#set-up-with-no-settings-in-code)
- [What the panel can change](#what-the-panel-can-change)
- [In code and in the panel](#in-code-and-in-the-panel)
- [When a change arrives](#when-a-change-arrives)
- [Project overrides](#project-overrides)
- [Password and what others can read](#password-and-what-others-can-read)
- [History and rollback](#history-and-rollback)
- [Try a change on one device](#try-a-change-on-one-device)
- [HTTP API](#http-api)

## The pages

| Page | Address | What it is for |
| --- | --- | --- |
| **Overview** | `/#/overview` | The start page. KPI cards with delta pills, stacked chart, needs attention issues, clickable app versions and systems, and live devices over 24 hours, 7 days or 30 days. |
| **Issues** | `/#/issues` | Stored errors and failed requests, grouped. Structured token search, saved views, bulk merge/resolve/ignore, In-App/Full stack inspector, vertical breadcrumbs, screenshots, tags, and sidebar triage metadata. See [Reports](reports.md). |
| **Releases** | `/#/releases` | Crash volume, device reach, new issues, regressed issues, and trend sparklines grouped by app version. |
| **Devices** | `/#/room-list` | Connected devices with Grid and compact List views. Open one to watch its console, network and screens live, switch tracking on or record. See [Track, record and act](remote-control.md). |
| **Recordings** | `/#/recordings` | Saved sessions with quiet row actions for replay, download, and deletion. See [Recordings](recordings.md). |
| **Settings** | `/#/settings` | Grouped left sub-sidebar for what apps capture, hide, report and show, plus webhooks, tokens, audit log, and server health. |
| **Lab** | `/#/lab` | What a device would send under draft settings. See [LOGSPY Lab](lab.md). |

On a wide screen the pages are in a sidebar. On a phone, Overview, Issues, Devices and Recordings are in a bottom bar, and **More** holds Releases, Settings, Lab and Docs.

## Themes, navigation & shortcuts

- **Light / System / Dark theme:** switch from the 3-segment control in the sidebar footer, the mobile top bar/sheet, or the `⌘K` Command Palette. Defaults to `System` and persists in `localStorage` (`logspy.theme`) with zero flash on reload.
- **Global project switcher:** pick a project once in the sidebar to scope Overview, Issues, Releases, and nav badges together.
- **Command Palette (`⌘K` / `Ctrl+K`):** jump to any page, project, theme, or Settings section, or trigger a quick issue search.
- **Devices Grid / List view:** toggle between cards and a compact table on desktop; preference persists in `localStorage`.

## What to do first

1. Start the server with a password: set `AUTH_PASSWORD`. Without one anyone who can reach the server can open the panel, and settings cannot be saved.
2. Run your app with `LOGSPY_SERVER` set and check that it shows under **Devices**. See [Getting started](getting-started.md).
3. On **Overview**, press **Turn on reports** if you want errors kept on the server. Read [what is stored](reports.md#what-a-report-contains) first.
4. Under **Settings**, add your own secret field names in **Privacy**, and try them in **Lab**.

## Settings

The Settings page changes what connected apps capture, hide and show, without a new build. The same settings can be changed with `logspy settings`, with the MCP tools for [AI agents](agents.md), or over [HTTP](#http-api).

**What the app's own code limits, the panel cannot open. Everything else the panel decides.**

## Set up with no settings in code

This is all the app needs:

```dart
import 'package:flutter/material.dart';
import 'package:logspy/logspy.dart';

void main() => LogSpy.run(() => runApp(const MyApp()));

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        builder: LogSpy.overlay, // floating button and viewer
        navigatorObservers: [LogSpy.navigatorObserver], // routes
        home: const Scaffold(),
      );
}
```

```bash
flutter run --dart-define=LOGSPY_ENABLED=true --dart-define=LOGSPY_SERVER=192.168.1.20:6752 --dart-define=LOGSPY_PROJECT=shop
```

Then:

1. Start the server with a password, or nothing can be saved: `docker run -d -p 6752:6752 -e AUTH_PASSWORD=choose-a-password ghcr.io/alisinaee/logspy-server:latest`.
2. Open `http://<host:port>/#/settings`, change what you want, and press **Save & Publish**.

Keep the app's code free of limits: everything you leave at its default can still be restricted from the panel. Leave `LOGSPY_TRACKING` unset if the panel should decide the tracking mode.

The app keeps its built-in privacy rules: the default secret names and [text patterns](security.md#text-patterns) stay on, and the panel cannot turn them off.

## What the panel can change

| Section | Settings |
| --- | --- |
| **Reports** | `reports.*`: store errors, store failed requests, auto-screenshot on issue (`reports.autoScreenshot`), steps before an error, plus the **Sentry SDK drop-in DSN** copy card. See [Reports](reports.md). |
| **Privacy** | `privacy.*`: extra header and field names, patterns, body limits, limits per URL. |
| **Capture** | `capture.*`: print, debugPrint, errors, network, `dart:io`, routes, storage, ignored URLs. |
| **Tracking** | `tracking.*`: mode, keep the last run, remote control, time zone, the label in the device list. |
| **Floating button & UI** | `ui.*`: floating button, title, two-finger hold, tabs, hidden sheet items. |
| **Theme & texts** | `theme.*` and `strings.*`: colours, corners, fonts, text direction and every text of the on-device UI. |
| **Devices & history** | Import and export as JSON, a copy of the CLI command, which devices have the current version, and the history. |
| **Webhooks & alerts** | Outgoing notifications to Slack, Discord, Telegram, or generic HTTPS endpoints (with optional HMAC-SHA256 signing) for new issues, regressed issues, **event spike threshold alerts** (`issue.threshold`), and uploaded recordings. |
| **Tokens & audit** | Scoped API tokens (`read`, `control`, `symbols`, `admin`) with RBAC roles (`admin`, `developer`, `viewer`) and recent audit log. Scripts can [use a token](#use-a-token) with a server 1.5.1 or newer. `LOGSPY_USERS` only sets a flag. |
| **Server & storage** | Disk usage for `reports.db` and recordings, uptime, active rooms, and recording retention pruning (`RECORDINGS_KEEP_DAYS`, `RECORDINGS_MAX_MB`). |
| **Stack symbolication** | Upload source maps and Dart symbol lookup maps via `/api/v1/symbols` or `logspy symbols upload` to symbolicate incoming error stacks before issue grouping. |

Every setting, with its limits, is in the [Settings reference](settings-reference.md). A field you leave unset goes back to what the app does.

These cannot be set from the panel:

| Not in the panel | Why |
| --- | --- |
| `enabled` | A build without LOGSPY never asks the server, so the server cannot turn it on. |
| `server`, `ssl`, `project` | The app needs them to find its settings. |
| `secret` | It locks the device's room, and settings can be read without a password. |
| Widgets and functions | Code cannot be sent: `logo`, the button's `icon` and `builder`, custom tabs, `menuItems`, `openShortcut`, `redactor`, `consoleRedactor`, and actions. |

### How the app and the panel join

| Setting | Result |
| --- | --- |
| `capture` switches | On only when the app and the panel both allow it. "On" in the panel means "allowed if the app allows it". |
| Secret names, patterns, ignored URLs, hidden sheet items | The panel's list is added to the app's. |
| Body limits | The lowest wins. |
| `tracking.remoteControl` | The panel can turn it off. It cannot turn on what the app set to `false`. |
| `reports.errors`, `reports.requests` | Off until the panel sets `true`. An app with `allowReports: false` never sends. |
| `tracking.mode` | The panel cannot make an on-demand app capture from the start. A choice a tester saved on the device wins over app and panel. |
| Everything else | The panel's value replaces the app's: `ui.showButton`, the look, the texts, the titles, the time zone, `tracking.keepLastRun`. |

`tracking.keepLastRun` keeps the end of a session on the device, already redacted. It leaves the device only when somebody uploads it.

## In code and in the panel

`LogSpyConfig`:

| In code | In the panel |
| --- | --- |
| `enabled`, `server`, `ssl`, `secret`, `project` | Not there. |
| `title` | `tracking.title` |
| `timeZone` | `tracking.timeZone` |
| `tracking` | `tracking.mode` |
| `remoteControl` | `tracking.remoteControl` (off only) |
| `allowReports` | `reports.errors`, `reports.requests` (`false` in code keeps them off) |
| `keepLastRun` | `tracking.keepLastRun` |
| `showFloatingButton` | `ui.showButton` |
| `capture` | `capture.*` and `privacy.*`, below |
| `theme` | `theme.*`, below |
| `ui` | `ui.*`, `theme.*`, `strings.*`, below |

`LogSpyCapture`:

| In code | In the panel |
| --- | --- |
| `print`, `debugPrint`, `errors`, `network`, `ioHttpClient`, `routes`, `storage` | `capture.` and the same name (off only) |
| `ignoreUrls` | `capture.ignoreUrls` (adds) |
| `redactHeaders` | `privacy.headers` (adds) |
| `redactBodyKeys`, `redactQueryParams` | `privacy.keys` (adds to both) |
| `redactPatterns` | `privacy.patterns` (adds) |
| `maxBodyBytes`, `bodyPreviewBytes` | `privacy.maxBodyBytes`, `privacy.bodyPreviewBytes` (lower only) |
| `urlLimits` | `privacy.urlLimits` |
| `redactor`, `consoleRedactor` | Code only. |

With only the app's `urlLimits`, the first part of a URL that matches counts. Once the server has a body limit of its own, every matching entry of the app and the server counts and the lowest wins.

`LogSpyUi` and `LogSpyTheme`:

| In code | In the panel |
| --- | --- |
| `LogSpyUi.title`, `followAppTheme`, `openWithTwoFingerHold`, `showButton` | `ui.` and the same name |
| `LogSpyUi.button`: `label`, `size`, `alignment`, `idleOpacity` | `ui.button.` and the same name |
| `LogSpyUi.tabs` | `ui.tabs` (built-in tabs; your custom tabs stay) |
| `LogSpyUi.hiddenMenuItems` | `ui.hiddenMenuItems` (adds) |
| `LogSpyTheme.light()`, `.dark()`, from the app's scheme | `theme.preset`: `light`, `dark`, `app` |
| `accent` of `LogSpyTheme.light` or `.dark` | `theme.accent` |
| A colour of `LogSpyTheme`, such as `card` | `theme.colors.card` |
| `radius`, `fontFamily`, `monoFontFamily` | `theme.` and the same name |
| `logo`, `menuItems`, `openShortcut`, button `icon` and `builder`, custom tabs | Code only. |

`LogSpyStrings`: every text is `strings.overrides.<name>` with the same name, `textDirection` is `strings.textDirection`, and `terms` is `strings.terms`.

```bash
logspy settings set 'strings.overrides={"viewLogs":"Open the logs"}' 'theme.colors={"card":"#1B1B22"}'
```

A map you set this way replaces the saved map, so send all the entries you want to keep.

The server's values are also applied on top of a later `LogSpy.setUi`.

## When a change arrives

| Device | When |
| --- | --- |
| Connected | The server tells it at once. It reads the settings again within about 2 seconds, also with remote control off. |
| Not connected | At its next start or connect. A mobile app reconnects when it returns to the foreground. |
| Offline at start | It uses the settings it read last, saved on the device. A device that never reached the server uses the app's own. |
| LOGSPY 1.1.x or older | Never. |

- A switch you turn off stops new items. It does not remove what was already captured or sent.
- `capture.debugPrint` off leaves that text out entirely, also as a `print` line. It still shows in the normal console.
- `capture.errors` off stops the error entries. What the app or Flutter prints about an error is console output and follows `capture.print` and `capture.debugPrint`.
- On the very first start, items captured before the first answer are redacted with the new names and patterns, but a switch that is off does not remove them.
- `capture.ioHttpClient` turned back on reaches `HttpClient` objects made after that.
- `capture.print` needs `LogSpy.run` or `LogSpy.zoneSpecification`, as without the panel.

`logspy settings push <device>` asks a device that is behind to read the settings again. Type `/settings` in a device's console to see the version it applies, its overrides and what it left out. If a change does not show, see [Troubleshooting](troubleshooting.md#my-change-does-not-reach-the-app).

## Project overrides

Besides the global settings you can save overrides for a project (`LOGSPY_PROJECT`, `default` when unset). In the panel press **Add project override**. From the command line:

```bash
logspy settings set --project shop privacy.maxBodyBytes=65536 --note "Smaller bodies for shop"
logspy settings get --project shop
logspy settings reset --project shop --all   # removes the override
```

A device gets the global settings joined with its project's override:

| Setting | Global and project together |
| --- | --- |
| `privacy.headers`, `privacy.keys`, `privacy.patterns`, `capture.ignoreUrls` | Both lists. |
| `privacy.maxBodyBytes`, `privacy.bodyPreviewBytes`, each URL in `privacy.urlLimits` | The lower value. |
| `capture.storage`, `tracking.remoteControl` | `false` in either wins. |
| `theme.colors`, `strings.overrides`, `strings.terms` | Joined by name. The project wins on the same name. |
| All others | The project's value when it has one, else the global one. |

So a project can turn on again a switch such as `capture.network` that the global settings turned off. It still cannot open what the app's code closed.

The name must match exactly. Override names have 1 to 64 letters, digits, `.`, `_` or `-`, and there are at most 50. A save is refused when a joined list would be too long for a device.

## Password and what others can read

Saving and rolling back need a panel password on the server (`AUTH_PASSWORD`). Without one the Settings page is read-only and a save gets `403 PASSWORD_REQUIRED`. The CLI and MCP server read the password from `LOGSPY_PASSWORD`.

| Request | Without a password on the server | With a password |
| --- | --- | --- |
| `GET /api/v1/settings?project=<name>` | Open | Open |
| `GET /api/v1/privacy-policy` | Open | Open |
| `GET /api/v1/settings`, `GET /api/v1/settings/history` | Open | Needs login |

The open project request returns the version and the merged settings of that project: names of hidden fields, ignored URLs, titles and texts. Anyone who can reach the server can read it, so never put a password, token or personal data in a setting.

## History and rollback

Every save gets the next version number and is kept with its time, note and settings. The server holds the newest 25, the current one included, in `/app/data/settings-history.json`.

```bash
logspy settings history
logspy settings rollback 3 --note "Back to the old limits"
```

In the panel the history is in the **Devices & history** section. A rollback restores the global settings and the project overrides of that version as a new version. To go back to "nothing set", use `logspy settings reset --all`, which resets the global settings and leaves project overrides.

A save sends the version you loaded. When somebody else saved first it is refused with `409 VERSION_CONFLICT`. Load again and repeat your change.

## Try a change on one device

A trial puts a draft on one device without publishing it:

```bash
logspy settings try <device> theme.accent=#2563EB capture.print=false
logspy settings try <device> draft.json
logspy settings try <device> --stop
```

In the panel, open [LOGSPY Lab](lab.md) and use **Try on a device**.

- The draft stays in memory. It ends after 60 minutes, at a restart or with `--stop`. A new trial replaces the old one.
- It goes on top of the published settings with the same rules as above. It can hide and restrict more, and change the look. It cannot turn back on what the published settings turned off.
- It needs remote control. A device with it off refuses the command.
- The sheet on the device says that it is trying draft settings, and the room tag `settings` ends with `+try`.
- The draft is at most 32 KB. The device's answer names the keys that were not valid.

## HTTP API

| Request | Purpose |
| --- | --- |
| `POST /api/v1/auth/verify` with `{"password": "..."}` | Returns `data.token`. Send it as `Authorization: Bearer <token>`. |
| `GET /api/v1/settings` | `version`, `updatedAt`, `note`, `settings`, `projects`, `editable`, `historyCount`. |
| `GET /api/v1/settings?project=<name>` | `version` and the merged `settings`. |
| `PUT /api/v1/settings` | Save. Body: `version`, `note`, `settings`, `projects`. |
| `GET /api/v1/settings/history` | Revisions, newest first. |
| `POST /api/v1/settings/rollback` | Body: `version` (current), `targetVersion`, `note`. |

Answers have the form `{"success": true, "data": ...}`.

A `PUT` replaces everything. `settings` must have six groups (`privacy`, `capture`, `tracking`, `ui`, `theme`, `strings`), a field you leave out becomes unset. The `reports` group is the exception: when a save leaves it out, the stored values are kept. Also, `projects` must be there (`{}` for none), and an unknown field is refused. So read, change and send back:

```bash
TOKEN=$(curl -s "$SERVER/api/v1/auth/verify" -H 'Content-Type: application/json' \
  -d "{\"password\":\"$LOGSPY_PASSWORD\"}" | jq -r .data.token)

curl -s "$SERVER/api/v1/settings" -H "Authorization: Bearer $TOKEN" \
  | jq '.data | {version, settings, projects, note: "Hide iban"}
        | .settings.privacy.keys += ["iban"]' \
  | curl -s -X PUT "$SERVER/api/v1/settings" -H "Authorization: Bearer $TOKEN" \
      -H 'Content-Type: application/json' --data-binary @-
```

`SERVER` is for example `http://192.168.1.20:6752`.

| Status and code | Meaning |
| --- | --- |
| `400 INVALID_SETTINGS` | A value or the shape is wrong; the message names it. The request is at most 256 KB and a note 200 characters. |
| `403 PASSWORD_REQUIRED` | The server has no password. |
| `404 VERSION_NOT_FOUND` | The version to roll back to is not in the history. |
| `409 VERSION_CONFLICT` | `version` is not the current one. |
| `500 SETTINGS_UNREADABLE`, `HISTORY_UNREADABLE`, `SETTINGS_NOT_SAVED` | A file in `/app/data` cannot be read or written. Nothing was changed. |

After a save the server sends `{"type": "settings", "data": {"version": N}}` to the connected rooms; see the [protocol](protocol.md#settings-changed). The older `/api/v1/privacy-policy` request still works and reads and writes the global privacy values.

See also: [LOGSPY Lab](lab.md), [Settings reference](settings-reference.md), [Command line](cli.md), [AI agents](agents.md) and [Security and privacy](security.md).

## Use a token

This needs a server 1.5.1 or newer. Up to 1.5.0 you can make tokens, but the server does not accept them.

Make a token in **Tokens & audit**. It starts with `lspy_` and is shown once. Send it like a login token:

```bash
curl -s "$SERVER/api/v1/reports/issues" -H "Authorization: Bearer $LOGSPY_TOKEN"
```

| Scope | What it allows |
| --- | --- |
| `read` | Read rooms, recordings, issues, settings and their history, symbols and server health. |
| `symbols` | List, upload and delete symbol files. |
| `control` | Change issue status, merge issues, and write notes, labels and screenshots. |
| `admin` | Everything above. Also delete issues and recordings, prune recordings, change settings and privacy rules, read and change webhooks, and read the audit log and the token list. |

The role of the token limits its scopes, whatever scopes it has:

| Role | Scopes it can use |
| --- | --- |
| `viewer` | `read` |
| `developer` | `read`, `control`, `symbols` |
| `admin` | All. The `admin` scope counts only for this role. |

- Tokens need a panel password. Without one the server is open and ignores them.
- A token cannot create or revoke tokens. Only the password login can.
- Successful changes made with a token are in the audit log as `token:<name>`.
- The CLI and the MCP server do not use tokens. They still log in with `LOGSPY_PASSWORD`.
- `LOGSPY_USERS` only sets a flag. It adds no logins.

| Status and code | Meaning |
| --- | --- |
| `401 API_TOKEN_INVALID` | The token is unknown or revoked, or the server cannot read its tokens file. |
| `401 API_TOKEN_EXPIRED` | The token has expired. |
| `403 API_TOKEN_SCOPE` | The token lacks the scope, or its role does not allow it. |
| `403 API_TOKEN_NOT_ALLOWED` | No token can do this. Log in with the password. |
