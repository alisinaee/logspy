# Settings reference

Every setting you can configure from the [Admin Panel](admin-panel.md), test in [LOGSPY Lab](lab.md), or manage with `logspy settings`. An app needs only `LOGSPY_ENABLED=true` and `LOGSPY_SERVER=host:port`; what its own code does not limit can then be set on the server. The [Admin Panel](admin-panel.md) page says when a change arrives, how project overrides join the global values and what the panel cannot set.

> Generated from `tool/settings_schema.json` by `dart run tool/gen_settings.dart`. Do not edit by hand.

## Security and merge rules

**What the app's own code limits, the panel cannot open. Everything else the panel decides.**

- **App limit wins:** a `capture.*` switch is on only when the app and the server have it on; redaction names and patterns and `capture.ignoreUrls` are joined with the app's own; byte limits are the lowest. Once the server has a body limit, every matching URL entry counts. `tracking.remoteControl` can turn remote control off, but never back on for an app that set `remoteControl: false`. `tracking.mode` cannot make an on-demand app capture from the start, and a tester's saved choice on the device wins over both. `reports.errors` and `reports.requests` are off until set to `true`, and stay off for an app that set `allowReports: false`.
- **Panel decides:** the look, the texts, the button, `ui.showButton`, the titles, the time zone and `tracking.keepLastRun` override the app when set. Leaving a field unset (`null`) goes back to the app.
- **Not in the panel:** `enabled`, `server`, `ssl`, `secret` and `project`, which are needed to find the settings, and code such as widgets and functions.
- **Password required to write:** Saving or rolling back settings requires `AUTH_PASSWORD` on the server. Devices read settings without a password, so never put secrets in them.

## Privacy & Limits

Hide more secrets and keep less of large bodies. You can only hide and limit more than the app does, never less.

| Setting | Type | Applies | Rule | Summary |
| --- | --- | --- | --- | --- |
| [`privacy.headers`](#setting-privacy-headers) | `string_list` | Live | app limit wins | Extra redacted headers |
| [`privacy.keys`](#setting-privacy-keys) | `string_list` | Live | app limit wins | Extra redacted field names |
| [`privacy.patterns`](#setting-privacy-patterns) | `enum_list` | Live | app limit wins | Enforced built-in patterns |
| [`privacy.maxBodyBytes`](#setting-privacy-maxbodybytes) | `nullable_int` | Live | app limit wins | Maximum body size (bytes) |
| [`privacy.bodyPreviewBytes`](#setting-privacy-bodypreviewbytes) | `nullable_int` | Live | app limit wins | Over-limit body preview (bytes) |
| [`privacy.urlLimits`](#setting-privacy-urllimits) | `int_map` | Live | app limit wins | Per-URL body limits |

<a id="setting-privacy-headers"></a>
### `privacy.headers`

Names of more request and response headers to hide. Their values are replaced on the device before anything is sent. The app's own list still applies. In code: LogSpyCapture.redactHeaders.

- **Label:** Extra redacted headers · **Type:** `string_list` · **Applies:** Live · **Rule:** app limit wins
- **Constraints:** Max entries: `100` · Max length: `64` chars
- **CLI:** `logspy settings set privacy.headers=x-internal-token,x-tenant-key`

<a id="setting-privacy-keys"></a>
### `privacy.keys`

Names of more fields to hide, in bodies, forms, stored values and URLs, at any depth. Capitals, _ and - do not matter. The app's own lists still apply. In code: LogSpyCapture.redactBodyKeys and redactQueryParams.

- **Label:** Extra redacted field names · **Type:** `string_list` · **Applies:** Live · **Rule:** app limit wins
- **Constraints:** Max entries: `100` · Max length: `64` chars
- **CLI:** `logspy settings set privacy.keys=iban,national_code`

<a id="setting-privacy-patterns"></a>
### `privacy.patterns`

Kinds of secret text to hide wherever they appear. jwt, auth_scheme, named_value, url_userinfo and card are already hidden unless the app switched them off; choosing them here keeps them on. phone and iran_national_id are hidden only when chosen. In code: LogSpyCapture.redactPatterns.

- **Label:** Enforced built-in patterns · **Type:** `enum_list` · **Applies:** Live · **Rule:** app limit wins
- **Constraints:** Allowed: `jwt`, `auth_scheme`, `named_value`, `url_userinfo`, `card`, `phone`, `iran_national_id`
- **CLI:** `logspy settings set privacy.patterns=jwt,card,phone`

<a id="setting-privacy-maxbodybytes"></a>
### `privacy.maxBodyBytes`

The largest request, response or WebSocket body to keep, in bytes (0 to 2,097,152). 0 records no bodies. The lower of this and the app's own limit is used. Leave it empty to keep the app's limit. In code: LogSpyCapture.maxBodyBytes.

- **Label:** Maximum body size (bytes) · **Type:** `nullable_int` · **Applies:** Live · **Rule:** app limit wins
- **Constraints:** Range: `0 .. 2097152`
- **CLI:** `logspy settings set privacy.maxBodyBytes=524288`

<a id="setting-privacy-bodypreviewbytes"></a>
### `privacy.bodyPreviewBytes`

How much of a text body over the limit is still shown, in bytes (0 to 2,097,152), after secrets are hidden. 0 shows only its size. The lower of this and the app's own value is used; an app that sets none shows 200 KB. In code: LogSpyCapture.bodyPreviewBytes.

- **Label:** Over-limit body preview (bytes) · **Type:** `nullable_int` · **Applies:** Live · **Rule:** app limit wins
- **Constraints:** Range: `0 .. 2097152`
- **CLI:** `logspy settings set privacy.bodyPreviewBytes=65536`

<a id="setting-privacy-urllimits"></a>
### `privacy.urlLimits`

A smaller body limit for some addresses: a part of the URL and a number of bytes, 0 for no body. When several entries match, the lowest wins. In code: LogSpyCapture.urlLimits.

- **Label:** Per-URL body limits · **Type:** `int_map` · **Applies:** Live · **Rule:** app limit wins
- **Constraints:** Range: `0 .. 2097152` · Max entries: `50`
- **CLI:** `logspy settings set 'privacy.urlLimits={"/export":65536,"/upload":0}'`

## Capture & Network

Choose what devices send, and skip noisy addresses. Anything the app's code switched off stays off.

| Setting | Type | Applies | Rule | Summary |
| --- | --- | --- | --- | --- |
| [`capture.print`](#setting-capture-print) | `nullable_bool` | Live | app limit wins | Capture print() |
| [`capture.debugPrint`](#setting-capture-debugprint) | `nullable_bool` | Live | app limit wins | Capture debugPrint() |
| [`capture.errors`](#setting-capture-errors) | `nullable_bool` | Live | app limit wins | Capture uncaught errors |
| [`capture.network`](#setting-capture-network) | `nullable_bool` | Live | app limit wins | Capture network calls |
| [`capture.ioHttpClient`](#setting-capture-iohttpclient) | `nullable_bool` | Live | app limit wins | Capture dart:io HttpClient |
| [`capture.routes`](#setting-capture-routes) | `nullable_bool` | Live | app limit wins | Capture navigation routes |
| [`capture.storage`](#setting-capture-storage) | `nullable_bool` | Live | app limit wins | Share app storage |
| [`capture.ignoreUrls`](#setting-capture-ignoreurls) | `string_list` | Live | app limit wins | Ignored URL substrings |

<a id="setting-capture-print"></a>
### `capture.print`

Send the lines the app writes with print. Switch it off to stop them. If the app's code switched it off, it stays off. In code: LogSpyCapture.print.

- **Label:** Capture print() · **Type:** `nullable_bool` · **Applies:** Live · **Rule:** app limit wins
- **CLI:** `logspy settings set capture.print=false`

<a id="setting-capture-debugprint"></a>
### `capture.debugPrint`

Send the lines the app writes with debugPrint. Switch it off and that text is not sent at all, not even as a print line; it still shows in the normal console. If the app's code switched it off, it stays off. In code: LogSpyCapture.debugPrint.

- **Label:** Capture debugPrint() · **Type:** `nullable_bool` · **Applies:** Live · **Rule:** app limit wins
- **CLI:** `logspy settings set capture.debugPrint=false`

<a id="setting-capture-errors"></a>
### `capture.errors`

Send an error entry for each crash and error the app did not handle. Switch it off to stop those entries; what the app or Flutter prints about an error is console output and follows the print and debugPrint switches. If the app's code switched it off, it stays off. In code: LogSpyCapture.errors.

- **Label:** Capture uncaught errors · **Type:** `nullable_bool` · **Applies:** Live · **Rule:** app limit wins
- **CLI:** `logspy settings set capture.errors=false`

<a id="setting-capture-network"></a>
### `capture.network`

Send the app's network requests, answers and WebSocket messages. Switch it off to stop them. If the app's code switched it off, it stays off. In code: LogSpyCapture.network.

- **Label:** Capture network calls · **Type:** `nullable_bool` · **Applies:** Live · **Rule:** app limit wins
- **CLI:** `logspy settings set capture.network=false`

<a id="setting-capture-iohttpclient"></a>
### `capture.ioHttpClient`

Also see requests made through Dart's own HTTP client, on phones and computers but not on the web. If the app's code switched it off, it stays off. When switched on again, only connections the app opens afterwards are seen. In code: LogSpyCapture.ioHttpClient.

- **Label:** Capture dart:io HttpClient · **Type:** `nullable_bool` · **Applies:** Live · **Rule:** app limit wins
- **CLI:** `logspy settings set capture.ioHttpClient=false`

<a id="setting-capture-routes"></a>
### `capture.routes`

Send which screens, dialogs and sheets the user opens and closes. Switch it off to stop this. If the app's code switched it off, it stays off. In code: LogSpyCapture.routes.

- **Label:** Capture navigation routes · **Type:** `nullable_bool` · **Applies:** Live · **Rule:** app limit wins
- **CLI:** `logspy settings set capture.routes=false`

<a id="setting-capture-storage"></a>
### `capture.storage`

Let the panel and the on-device viewer show the values the app has saved on the device. Switch it off to block this. If the app's code switched it off, it stays off. In code: LogSpyCapture.storage.

- **Label:** Share app storage · **Type:** `nullable_bool` · **Applies:** Live · **Rule:** app limit wins
- **CLI:** `logspy settings set capture.storage=false`

<a id="setting-capture-ignoreurls"></a>
### `capture.ignoreUrls`

Requests whose address contains any of these texts are not recorded at all. The app's own list still applies. In code: LogSpyCapture.ignoreUrls.

- **Label:** Ignored URL substrings · **Type:** `string_list` · **Applies:** Live · **Rule:** app limit wins
- **Constraints:** Max entries: `100` · Max length: `200` chars
- **CLI:** `logspy settings set capture.ignoreUrls=/health,/analytics`

## Tracking & Control

When devices record, whether the last session is kept, remote control and the device clock.

| Setting | Type | Applies | Rule | Summary |
| --- | --- | --- | --- | --- |
| [`tracking.mode`](#setting-tracking-mode) | `nullable_enum` | Live | app limit wins | Tracking mode |
| [`tracking.keepLastRun`](#setting-tracking-keeplastrun) | `nullable_bool` | Live | panel decides | Keep last run for crash upload |
| [`tracking.remoteControl`](#setting-tracking-remotecontrol) | `nullable_bool` | Live | app limit wins | Allow remote control |
| [`tracking.timeZone`](#setting-tracking-timezone) | `nullable_string` | Live | panel decides | On-device time zone |
| [`tracking.title`](#setting-tracking-title) | `nullable_string` | Live | panel decides | Device list label |

<a id="setting-tracking-mode"></a>
### `tracking.mode`

Whether a device records from the start (always) or waits until a tester turns tracking on (on-demand). An app whose code says on-demand stays on-demand, and a choice the tester saved on the device wins. Leave it empty to keep the app's choice. In code: LogSpyConfig.tracking.

- **Label:** Tracking mode · **Type:** `nullable_enum` · **Applies:** Live · **Rule:** app limit wins
- **Constraints:** Allowed: `always`, `on-demand`
- **CLI:** `logspy settings set tracking.mode=on-demand`

<a id="setting-tracking-keeplastrun"></a>
### `tracking.keepLastRun`

Keep the last part of each session on the device, with secrets hidden, so a tester can upload it after a crash or restart. Nothing is sent until somebody uploads it. Leave it empty to keep the app's choice, which is off unless the app turns it on. In code: LogSpyConfig.keepLastRun.

- **Label:** Keep last run for crash upload · **Type:** `nullable_bool` · **Applies:** Live · **Rule:** panel decides
- **CLI:** `logspy settings set tracking.keepLastRun=true`

<a id="setting-tracking-remotecontrol"></a>
### `tracking.remoteControl`

Whether the panel, the command line and AI agents may turn tracking on and off, record and run the app's actions. You can switch it off here. If the app's code switched it off, it stays off. In code: LogSpyConfig.remoteControl.

- **Label:** Allow remote control · **Type:** `nullable_bool` · **Applies:** Live · **Rule:** app limit wins
- **CLI:** `logspy settings set tracking.remoteControl=false`

<a id="setting-tracking-timezone"></a>
### `tracking.timeZone`

The clock used for times in the on-device viewer, export file names and recording titles: local, utc, or a fixed difference written as UTC+03:30 or UTC-05:00 (two digits for hours and minutes, hours up to 14). In code: LogSpyConfig.timeZone.

- **Label:** On-device time zone · **Type:** `nullable_string` · **Applies:** Live · **Rule:** panel decides
- **Constraints:** Max length: `24` chars
- **CLI:** `logspy settings set tracking.timeZone=UTC+03:30`

<a id="setting-tracking-title"></a>
### `tracking.title`

The name of these devices in the panel's device list, in place of the app's own name. In code: LogSpyConfig.title.

- **Label:** Device list label · **Type:** `nullable_string` · **Applies:** Live · **Rule:** panel decides
- **Constraints:** Max length: `60` chars
- **CLI:** `logspy settings set 'tracking.title=Checkout build'`

## Floating Button & UI

The floating button, the title, the two-finger gesture, the viewer's tabs and the rows of the sheet.

| Setting | Type | Applies | Rule | Summary |
| --- | --- | --- | --- | --- |
| [`ui.showButton`](#setting-ui-showbutton) | `nullable_bool` | Live | panel decides | Show floating button |
| [`ui.title`](#setting-ui-title) | `nullable_string` | Live | panel decides | On-device title |
| [`ui.followAppTheme`](#setting-ui-followapptheme) | `nullable_bool` | Live | panel decides | Follow host app theme |
| [`ui.openWithTwoFingerHold`](#setting-ui-openwithtwofingerhold) | `nullable_bool` | Live | panel decides | Open viewer with two-finger hold |
| [`ui.button.label`](#setting-ui-button-label) | `nullable_string` | Live | panel decides | Floating button label |
| [`ui.button.size`](#setting-ui-button-size) | `nullable_number` | Live | panel decides | Floating button size (px) |
| [`ui.button.idleOpacity`](#setting-ui-button-idleopacity) | `nullable_number` | Live | panel decides | Button idle opacity |
| [`ui.button.alignment`](#setting-ui-button-alignment) | `nullable_enum` | Live | panel decides | Default button position |
| [`ui.tabs`](#setting-ui-tabs) | `nullable_enum_list` | Live | panel decides | Viewer tabs and order |
| [`ui.hiddenMenuItems`](#setting-ui-hiddenmenuitems) | `enum_list` | Live | panel decides | Hidden sheet items |

<a id="setting-ui-showbutton"></a>
### `ui.showButton`

Show or hide the small floating LOGSPY button in the app. Leave it empty to keep the app's choice, which is to show it. In code: LogSpyUi.showButton.

- **Label:** Show floating button · **Type:** `nullable_bool` · **Applies:** Live · **Rule:** panel decides
- **CLI:** `logspy settings set ui.showButton=true`

<a id="setting-ui-title"></a>
### `ui.title`

The title at the top of the on-device sheet and viewer. Leave it empty to keep the app's title, or LOGSPY. In code: LogSpyUi.title.

- **Label:** On-device title · **Type:** `nullable_string` · **Applies:** Live · **Rule:** panel decides
- **Constraints:** Max length: `48` chars
- **CLI:** `logspy settings set 'ui.title=QA Inspector'`

<a id="setting-ui-followapptheme"></a>
### `ui.followAppTheme`

Give the on-device viewer the colours of the app around it, adjusted so text stays readable. In code: LogSpyUi.followAppTheme.

- **Label:** Follow host app theme · **Type:** `nullable_bool` · **Applies:** Live · **Rule:** panel decides
- **CLI:** `logspy settings set ui.followAppTheme=true`

<a id="setting-ui-openwithtwofingerhold"></a>
### `ui.openWithTwoFingerHold`

Let testers open the viewer by holding two fingers on the screen. Useful when the floating button is hidden. In code: LogSpyUi.openWithTwoFingerHold.

- **Label:** Open viewer with two-finger hold · **Type:** `nullable_bool` · **Applies:** Live · **Rule:** panel decides
- **CLI:** `logspy settings set ui.openWithTwoFingerHold=true`

<a id="setting-ui-button-label"></a>
### `ui.button.label`

The letters inside the floating button, 1 to 6 characters. LS when nothing sets it. In code: LogSpyButton.label.

- **Label:** Floating button label · **Type:** `nullable_string` · **Applies:** Live · **Rule:** panel decides
- **Constraints:** Max length: `6` chars
- **CLI:** `logspy settings set ui.button.label=QA`

<a id="setting-ui-button-size"></a>
### `ui.button.size`

How wide the floating button is, 36 to 80 (52 when nothing sets it). The area that reacts to a touch is at least 44. In code: LogSpyButton.size.

- **Label:** Floating button size (px) · **Type:** `nullable_number` · **Applies:** Live · **Rule:** panel decides
- **Constraints:** Range: `36 .. 80`
- **CLI:** `logspy settings set ui.button.size=48`

<a id="setting-ui-button-idleopacity"></a>
### `ui.button.idleOpacity`

How solid the floating button looks while nobody touches it, from 0.1 (faint) to 1 (solid). In code: LogSpyButton.idleOpacity.

- **Label:** Button idle opacity · **Type:** `nullable_number` · **Applies:** Live · **Rule:** panel decides
- **Constraints:** Range: `0.1 .. 1.0`
- **CLI:** `logspy settings set ui.button.idleOpacity=0.65`

<a id="setting-ui-button-alignment"></a>
### `ui.button.alignment`

Where the floating button first appears. A tester can drag it elsewhere. In code: LogSpyButton.alignment.

- **Label:** Default button position · **Type:** `nullable_enum` · **Applies:** Live · **Rule:** panel decides
- **Constraints:** Allowed: `right-top`, `right-center`, `right-bottom`, `left-top`, `left-center`, `left-bottom`
- **CLI:** `logspy settings set ui.button.alignment=left-bottom`

<a id="setting-ui-tabs"></a>
### `ui.tabs`

Which of the built-in tabs the viewer shows, in which order. Leave it empty to keep the app's tabs, all six when the app chose none. Tabs the app added itself always stay. In code: LogSpyUi.tabs.

- **Label:** Viewer tabs and order · **Type:** `nullable_enum_list` · **Applies:** Live · **Rule:** panel decides
- **Constraints:** Allowed: `console`, `network`, `routes`, `errors`, `storage`, `system`
- **CLI:** `logspy settings set ui.tabs=errors,network,console,routes`

<a id="setting-ui-hiddenmenuitems"></a>
### `ui.hiddenMenuItems`

Rows to remove from the on-device sheet, in addition to those the app already hides. In code: LogSpyUi.hiddenMenuItems.

- **Label:** Hidden sheet items · **Type:** `enum_list` · **Applies:** Live · **Rule:** panel decides
- **Constraints:** Allowed: `tracking`, `recording`, `status`, `details`, `debugLink`, `keepLogs`, `viewLogs`, `settings`, `upload`, `actions`
- **CLI:** `logspy settings set ui.hiddenMenuItems=debugLink,keepLogs`

## Theme & Branding

Light or dark, colours, corners and fonts of the on-device screens.

| Setting | Type | Applies | Rule | Summary |
| --- | --- | --- | --- | --- |
| [`theme.preset`](#setting-theme-preset) | `nullable_enum` | Live | panel decides | Theme preset |
| [`theme.accent`](#setting-theme-accent) | `nullable_color` | Live | panel decides | Brand accent color |
| [`theme.colors`](#setting-theme-colors) | `string_map` | Live | panel decides | Theme colors |
| [`theme.radius`](#setting-theme-radius) | `nullable_number` | Live | panel decides | Corner radius (px) |
| [`theme.fontFamily`](#setting-theme-fontfamily) | `nullable_string` | Live | panel decides | UI font family |
| [`theme.monoFontFamily`](#setting-theme-monofontfamily) | `nullable_string` | Live | panel decides | Monospace font family |

<a id="setting-theme-preset"></a>
### `theme.preset`

The base look of the viewer: dark, light, or app to follow the app's own colours. dark and light replace colours the app chose. Leave it empty to keep the app's look. In code: LogSpyTheme.

- **Label:** Theme preset · **Type:** `nullable_enum` · **Applies:** Live · **Rule:** panel decides
- **Constraints:** Allowed: `dark`, `light`, `app`
- **CLI:** `logspy settings set theme.preset=light`

<a id="setting-theme-accent"></a>
### `theme.accent`

The main colour of buttons, chips and the floating button, written as #RRGGBB. It is adjusted so text stays readable. A colour named accent under Theme colors wins over this. In code: the accent of LogSpyTheme.

- **Label:** Brand accent color · **Type:** `nullable_color` · **Applies:** Live · **Rule:** panel decides
- **CLI:** `logspy settings set theme.accent=#2563EB`

<a id="setting-theme-colors"></a>
### `theme.colors`

Set any colour of the on-device screens by its name, as #RRGGBB. They are used exactly as written, so check that text stays readable. In code: the fields of LogSpyTheme.

- **Label:** Theme colors · **Type:** `string_map` · **Applies:** Live · **Rule:** panel decides
- **Constraints:** Allowed: `background`, `card`, `popover`, `muted`, `foreground`, `mutedForeground`, `border`, `accent`, `accentForeground`, `accentText`, `success`, `warning`, `destructive`, `info` · Max entries: `14` · Max length: `7` chars
- **CLI:** `logspy settings set 'theme.colors={"background":"#101014"}'`

<a id="setting-theme-radius"></a>
### `theme.radius`

How round the corners of cards, sheets and buttons are, from 0 (square) to 24. In code: LogSpyTheme.radius.

- **Label:** Corner radius (px) · **Type:** `nullable_number` · **Applies:** Live · **Rule:** panel decides
- **Constraints:** Range: `0 .. 24`
- **CLI:** `logspy settings set theme.radius=8`

<a id="setting-theme-fontfamily"></a>
### `theme.fontFamily`

The name of a font that the app already includes. Leave it empty for the device's usual font. In code: LogSpyTheme.fontFamily.

- **Label:** UI font family · **Type:** `nullable_string` · **Applies:** Live · **Rule:** panel decides
- **Constraints:** Max length: `64` chars
- **CLI:** `logspy settings set theme.fontFamily=Inter`

<a id="setting-theme-monofontfamily"></a>
### `theme.monoFontFamily`

The name of an equal-width font that the app already includes, used for logs, addresses and data. Leave it empty for the device's own. In code: LogSpyTheme.monoFontFamily.

- **Label:** Monospace font family · **Type:** `nullable_string` · **Applies:** Live · **Rule:** panel decides
- **Constraints:** Max length: `64` chars
- **CLI:** `logspy settings set theme.monoFontFamily=JetBrainsMono`

## Strings & Language

Reading direction and the words of the on-device screens.

| Setting | Type | Applies | Rule | Summary |
| --- | --- | --- | --- | --- |
| [`strings.textDirection`](#setting-strings-textdirection) | `nullable_enum` | Live | panel decides | UI text direction |
| [`strings.overrides`](#setting-strings-overrides) | `string_map` | Live | panel decides | UI text overrides |
| [`strings.terms`](#setting-strings-terms) | `string_map` | Live | panel decides | Vocabulary term translations |

<a id="setting-strings-textdirection"></a>
### `strings.textDirection`

The reading direction of the on-device screens: auto follows the app, ltr is left to right, rtl is right to left. Log lines and addresses always read left to right. In code: LogSpyStrings.textDirection.

- **Label:** UI text direction · **Type:** `nullable_enum` · **Applies:** Live · **Rule:** panel decides
- **Constraints:** Allowed: `auto`, `ltr`, `rtl`
- **CLI:** `logspy settings set strings.textDirection=rtl`

<a id="setting-strings-overrides"></a>
### `strings.overrides`

Replace any text of the on-device screens with your own. Unknown names are reported and left out. In code: the fields of LogSpyStrings.

- **Label:** UI text overrides · **Type:** `string_map` · **Applies:** Live · **Rule:** panel decides
- **Constraints:** Max entries: `250` · Max length: `500` chars
- **CLI:** `logspy settings set 'strings.overrides={"viewLogs":"Open Inspector"}'`

<a id="setting-strings-terms"></a>
### `strings.terms`

Translate the short words the viewer shows for kinds of things, such as page, dialog, image or Screen. In code: LogSpyStrings.terms.

- **Label:** Vocabulary term translations · **Type:** `string_map` · **Applies:** Live · **Rule:** panel decides
- **Constraints:** Max entries: `40` · Max length: `80` chars
- **CLI:** `logspy settings set 'strings.terms={"page":"Screen"}'`

## Reports

Let devices report errors and failed requests to the server, where they are stored and listed as issues. Off until you switch it on.

| Setting | Type | Applies | Rule | Summary |
| --- | --- | --- | --- | --- |
| [`reports.errors`](#setting-reports-errors) | `nullable_bool` | Live | app limit wins | Store errors |
| [`reports.requests`](#setting-reports-requests) | `nullable_bool` | Live | app limit wins | Store failed requests |
| [`reports.autoScreenshot`](#setting-reports-autoscreenshot) | `nullable_bool` | Live | app limit wins | Auto-screenshot on issue |
| [`reports.breadcrumbs`](#setting-reports-breadcrumbs) | `nullable_int` | Live | panel decides | Steps before an error |

<a id="setting-reports-errors"></a>
### `reports.errors`

Store every error on this server and list it under Issues. A report has the message, stack trace, screen, app version, device, the id from identify and the steps before it, with secrets hidden. Leave it empty to keep it off. If the app's code switched reports off, it stays off. Needs an app with a LOGSPY newer than 1.2.0. In code: LogSpyConfig.allowReports.

- **Label:** Store errors · **Type:** `nullable_bool` · **Applies:** Live · **Rule:** app limit wins
- **CLI:** `logspy settings set reports.errors=true`

<a id="setting-reports-requests"></a>
### `reports.requests`

Store every request that got no answer or a status of 500 and above, and list it under Issues. A report has the method, address, status, time taken, screen, app version, device, the id from identify and the steps before it, with secrets hidden. Bodies and headers are never sent. Leave it empty to keep it off. If the app's code switched reports off, it stays off. Needs an app with a LOGSPY newer than 1.2.0. In code: LogSpyConfig.allowReports.

- **Label:** Store failed requests · **Type:** `nullable_bool` · **Applies:** Live · **Rule:** app limit wins
- **CLI:** `logspy settings set reports.requests=true`

<a id="setting-reports-autoscreenshot"></a>
### `reports.autoScreenshot`

Automatically attach a masked screenshot (with LogSpyMask applied) when an error or failed request is reported to Issues. Leave it empty to keep it off. Requires LogSpyConfig.allowReports and LogSpyConfig.allowScreenshot to be enabled in the app. In code: LogSpyConfig.allowScreenshot.

- **Label:** Auto-screenshot on issue · **Type:** `nullable_bool` · **Applies:** Live · **Rule:** app limit wins
- **CLI:** `logspy settings set reports.autoScreenshot=true`

<a id="setting-reports-breadcrumbs"></a>
### `reports.breadcrumbs`

How many steps before the error go along with a report, 0 to 50. A step is a log line, a screen, a request or an earlier error, with secrets hidden. 0 sends none. Leave it empty for 20. It does nothing while both kinds of report are off.

- **Label:** Steps before an error · **Type:** `nullable_int` · **Applies:** Live · **Rule:** panel decides
- **Constraints:** Range: `0 .. 50`
- **CLI:** `logspy settings set reports.breadcrumbs=30`

