# Reports

Reports keep the errors and failed requests of your apps on your LOGSPY server, so you can see them later, also when no device is connected. The panel groups them into **issues**: what is broken, since when, on how many devices and in which version.

Reports are **off** until an admin switches them on, because they store data on the server. They need a newer server, and an app built with a LOGSPY newer than 1.2.0.

- [Turn them on](#turn-them-on)
- [What a report contains](#what-a-report-contains)
- [What makes an error the same issue](#what-makes-an-error-the-same-issue)
- [Resolve, ignore and came back](#resolve-ignore-and-came-back)
- [Limits and how long reports are kept](#limits-and-how-long-reports-are-kept)
- [When nothing arrives](#when-nothing-arrives)
- [Forbid reports in code](#forbid-reports-in-code)
- [Minified web stacks](#minified-web-stacks)
- [Command line and AI agents](#command-line-and-ai-agents)
- [HTTP API](#http-api)
- [Compared with Sentry](#compared-with-sentry)

## Turn them on

The server needs a panel password (`AUTH_PASSWORD`), or its settings cannot be changed.

- **Panel:** open **Overview** and press **Turn on reports**. This switches on errors and failed requests for all projects. No new app build is needed.
- **Settings:** the **Reports** section of the Settings page has each switch, also per project.
- **Command line:**

```bash
logspy settings set reports.errors=true reports.requests=true
logspy settings set --project shop reports.requests=false   # one project differs
```

| Setting | Meaning | Empty means |
| --- | --- | --- |
| `reports.errors` | Store errors. | Off |
| `reports.requests` | Store failed requests: no answer, or status 500 and above. | Off |
| `reports.autoScreenshot` | Auto-capture and attach a screenshot when an issue fires. | Off |
| `reports.breadcrumbs` | How many steps before the error go along, 0 to 50. | 20 |

A project's value replaces the global one. See the [settings reference](settings-reference.md#reports).

To try it, run this from a button in your app and wait a few seconds:

```dart
throw StateError('LOGSPY test error');
```

## What a report contains

| Part | Content |
| --- | --- |
| The problem | Time, type, message and stack trace of an error. For a request: method, URL, status, status text and time taken. |
| Where | The screen (route) the app was on. |
| App and device | Project, app name, version and build, device model, OS and its version, the device's room address, the SDK version. |
| User | The id you pass to `LogSpy.identify`, when you do. Traits are not sent. |
| What happened before | The last steps: log lines, screens, finished requests and earlier errors. |

A report **never** contains request or response bodies, request or response headers, stored values or the room secret. The server keeps only the fields above and drops any other.

[Redaction](security.md#redaction) is applied when something is recorded, and again right before it is sent. A secret with no secret name and no known shape can still be in a message, a log line or a URL path. Rules you add later do not change what the server has already stored.

## What makes an error the same issue

Issues are always per project, and errors are kept apart from requests.

- **Errors:** the type, and the first 3 frames of your own code (function and file, without line numbers). Frames of Dart, Flutter, LOGSPY and `main.dart.js` are skipped.
- **Errors without such a frame:** the type and the message, with UUIDs, long hex values, numbers and quoted text replaced by placeholders.
- **Requests:** method, host, path and status. Parts of the path that look like ids become `:id`, and the query does not count. So `POST /orders/1042` and `POST /orders/1043` with status 503 are one issue, `POST /orders/:id 503`.

A request that got no answer shows as `no answer`.

## Resolve, ignore and came back

| Status | Meaning |
| --- | --- |
| Open | Needs attention. Every new issue starts here. |
| Resolved | You fixed it. If it arrives again it is opened again and labelled **Came back**. |
| Ignored | It stays ignored. Its events are still counted. |

A device that was offline can deliver an old error later. That also opens a resolved issue again.

**Delete** removes an issue and its events. If the same problem happens again, it appears as a new issue.

In the panel, move in the list with the arrow keys or `j` and `k`, open with Enter and resolve with `e`. An issue's page shows tag pills, a structured **In-App / Full** stack trace inspector, the request, a vertical breadcrumb rail, screenshots, older events, activity notes, and a sidebar **Triage** card (assignee, labels, linked recording). Use **Resolve in `<version>`** from the Resolve dropdown so late reports from older builds do not reopen fixed issues. **Copy** puts the issue on the clipboard as Markdown (and the overflow menu has **Copy as GitHub issue**). When the device is still connected, **Debug** opens it or captures a live screenshot.

### Structured search & saved views

Filter issues with Sentry-style tokens directly in the search bar (or click the token chips):

| Token | Meaning |
| --- | --- |
| `is:open`, `is:resolved`, `is:ignored`, `is:regressed` | Filter by status or regressed issues |
| `kind:error`, `kind:request` | Errors only or failed requests only |
| `os:iOS` | Filter by operating system |
| `version:2.4.1` (alias `release:`) | Filter by app version |
| `user:demo-1042` | Filter by identified user |
| `tag:env:prod` | Filter by custom event tag (`key` or `key:value`) |

Built-in view pills (**Regressed**, **Errors**, **Failed requests**) and **Save view** let you bookmark custom filter combinations in `localStorage`.

### Releases, tags, merging & spike alerts

- **Releases (`/#/releases`):** see events, affected devices, new issues, regressed issues, and a trend sparkline per app version, with one-click drill-down into Issues.
- **Custom tags:** events accept an optional `tags` map (up to 20 key/value pairs); click any tag value bar in an issue's sidebar to filter issues with that tag.
- **Issue merging:** select two or more issues in the list and press **Merge** to combine their events, stats, devices, tags, screenshots, and notes into a primary issue.
- **Spike threshold webhooks:** configure an `issue.threshold` rule in **Settings → Webhooks & alerts** (e.g. `≥ 10 events in 5 minutes`) with cooldown deduplication.

## Limits and how long reports are kept

| Limit | Value |
| --- | --- |
| Days kept | 30. Set `REPORTS_KEEP_DAYS` on the server, 1 to 365. |
| Stored events | 100 per issue and 20,000 in all. The oldest are removed first; the counts stay right. |
| Issues | 5,000 in all. Over that, the largest project loses its oldest ones first, resolved and ignored before open. |
| Posts | 600 a minute from one address. Set `TRUST_PROXY=true` or a comma-separated IP/CIDR allowlist when running behind a reverse proxy so `X-Forwarded-For` is resolved safely. |
| Ingest auth | Optional. Set `LOGSPY_INGEST_KEY` (global) or `LOGSPY_INGEST_KEYS=shop=key1,ops=key2` (per project) on the server, and `--dart-define=LOGSPY_INGEST_KEY=...` on the app. |
| One post | 256 KB and 20 events. |
| Text | Message 4,000 characters, stack 32,000, URL 2,000, route 500, each step 500, type and names 200. Longer text is cut. |

On the device:

- The same error again within 10 seconds usually becomes one event with a higher count.
- At most 100 events an hour, and 50 waiting in memory. 30 of the 100 are kept for crashes (uncaught and Flutter errors), so a flood of logged errors or failed requests cannot hide a later crash.
- What could not be sent is kept on the device, up to 20 events and 200 KB, and sent at the next start or reconnect.

Reports are stored in `data/reports.db` (`/app/data` in Docker), so keep that volume. If the server cannot use the file, the report requests answer `503 REPORTS_UNAVAILABLE` and the rest of the server keeps working.

## When nothing arrives

| Cause | What to do |
| --- | --- |
| Reports are off, globally or for this project | [Turn them on](#turn-them-on) and check the project's settings. |
| The app has LOGSPY 1.2.0 or older | Update the package and build again. |
| The app sets `allowReports: false` | Only a new build changes this. |
| `LogSpy.pause()`, or tracking is off (also an on-demand device nobody switched on) | Only what LOGSPY captured is reported. |
| First launch of the app | Errors from before the server's settings arrived are not reported. Later starts use the saved settings. |
| `capture.errors` is off | Flutter errors and uncaught errors are not reported. `LogSpy.log` errors and Talker errors still are. |
| Talker logs a failed request as an error | That copy is not reported. The request itself is, when `reports.requests` is on and it got no answer or a status of 500 and above. |
| `capture.network` is off, or the URL is in `ignoreUrls` | That request is not captured, so it is not reported. |
| The request was cancelled, or the status is below 500 | It does not count as failed. |
| The device cannot reach the server | The events wait and are sent later. On the web, check [CORS](troubleshooting.md#web-cors-error). |

## Forbid reports in code

```dart
LogSpy.run(
  () => runApp(const MyApp()),
  config: LogSpyConfig.fromEnvironment().copyWith(allowReports: false),
);
```

The app then never sends a report, and the panel cannot turn it on.

## Minified web stacks

A web release build has a minified stack in `main.dart.js`. The server shows it as it came and does not translate it back with source maps. Such errors are grouped by type and message. Type names can be minified too and can change between builds, so one problem can show up as a new issue after a release.

## Command line and AI agents

```bash
logspy issues                                  # open issues of the last 7 days
logspy issues list --kind error --range 24h --search checkout
logspy issues show <id>                        # stack and what happened before
logspy issues resolve <id>                     # also: ignore, reopen
```

`list` takes `--project`, `--status` (`open`, `resolved`, `ignored`, `all`), `--kind` (`error`, `request`), `--range` (`24h`, `7d`, `30d`), `--search`, `--limit` (up to 200) and `--json`. Server and password work as for `logspy settings`.

AI agents get the `list_issues` and `get_issue` tools. `set_issue_status` needs `--allow-control`. Issue text comes from apps, so it is marked as untrusted data. See [AI agents](agents.md).

## HTTP API

Apps send reports without a login:

| Request | Purpose |
| --- | --- |
| `POST /api/v1/reports/events` | Stores events (including optional `tags` and `screenshot`). Answers `{"accepted": n, "dropped": n, "issueIds": [...]}` in `data`. The shape is in the [protocol](protocol.md#reports). |
| `POST /api/:project/envelope/` | Sentry SDK drop-in Envelope endpoint (supports `gzip`/`deflate`, `X-Sentry-Auth` / `sentry_key`). |
| `POST /api/:project/store/` | Sentry SDK drop-in Store endpoint (single JSON event). |

The panel's requests need a login when the server has a password:

| Request | Purpose |
| --- | --- |
| `GET /api/v1/reports/summary` | Figures, chart, top issues, versions and systems. Takes `range` and `project`. |
| `GET /api/v1/reports/releases` | Release health per app version with 14-point sparklines. Takes `range` and `project`. |
| `GET /api/v1/reports/issues` | The list. Takes `project`, `status`, `kind`, `q` (supports inline tokens), `version`, `os`, `user`, `tag`, `regressed`, `range`, `sort` (`last`, `first`, `count`, `devices`), `offset` and `limit` (50, at most 200). |
| `GET /api/v1/reports/issues/:id` | One issue with its counts, `tags` breakdown, newest 50 stored events and latest event. Takes `range`. |
| `GET /api/v1/reports/issues/:id/events/:eventId` | One stored event. |
| `POST /api/v1/reports/issues/status` | `{"ids": [...], "status": "resolved", "resolvedVersion": "current"}`, at most 200 ids. `resolvedVersion` is optional. |
| `POST /api/v1/reports/issues/merge` | `{"primaryId": "...", "mergeIds": ["..."]}` (1 to 50 issues merged into `primaryId`). |
| `DELETE /api/v1/reports/issues` | `{"ids": [...]}`, at most 200 ids. |
| `GET`, `POST /api/v1/reports/issues/:id/notes`, `DELETE .../notes/:noteId` | Notes on an issue. |
| `PUT /api/v1/reports/issues/:id/meta` | `assignee`, `labels` and `recordingId` of an issue. |
| `GET`, `POST /api/v1/reports/issues/:id/screenshots`, `DELETE .../screenshots/:shotId` | Screenshots of an issue. |
| `GET /api/v1/reports/screenshots/:shotId` | One screenshot. |

Answers have the form `{"success": true, "data": ...}`. Times are in milliseconds. `range` is `24h`, `7d` (default) or `30d`.

| Status and code | Meaning |
| --- | --- |
| `400 INVALID_REPORT` | A request or a filter is not valid. |
| `403 REPORTS_OFF` | All events of a post are of a kind that is off for the project. |
| `404 ISSUE_NOT_FOUND` | No such issue or event. |
| `413 REPORT_TOO_LARGE` | Over 256 KB or 20 events. |
| `429 RATE_LIMITED` | Too many posts; see `Retry-After`. |
| `503 REPORTS_UNAVAILABLE` | The server cannot store or read reports. |

## Compared with Sentry

LOGSPY includes core day-to-day Sentry workflows inside a single self-hosted binary + SQLite database:

- **Error & failed-request grouping**, breadcrumbs, stack symbolication (`POST /api/v1/symbols`), custom event tags (`tag:key:value`), and **issue merging** (`POST /api/v1/reports/issues/merge`).
- **Releases** (`/#/releases`, `GET /api/v1/reports/releases`) and **version-aware resolution** ("Resolve in current version" keeps late events from older builds from reopening fixed issues).
- **Structured search & saved views** (`is:regressed`, `kind:error`, `os:iOS`, `version:2.4.1`, `user:42`, `tag:env:prod`).
- **Alerts & webhooks** (Slack, Discord, Telegram, HMAC-signed HTTPS) for new issues, regressions, uploaded recordings, and **event spike threshold rules** (`issue.threshold`).
- **Screenshots** (auto-capture on issue, mobile manual report, panel upload, and live device capture).
- **Sentry SDK drop-in compatibility:** apps using official Sentry SDKs can point their DSN at `http://<key>@<host>/<project>` (`/api/:project/envelope/` and `/api/:project/store/`).

Features intentionally skipped to stay lightweight: Kafka/ClickHouse-scale distributed storage, continuous CPU profiling, and full DOM session replay at enterprise scale. You can still run both side by side: LOGSPY keeps calling the handlers that were there before, as in [Integrations](integrations.md#sentry).
