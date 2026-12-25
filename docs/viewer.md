# On-device viewer

The viewer shows what LOGSPY recorded on the phone itself, so a tester can read logs and send them without a laptop. It needs `LogSpy.overlay` as the app's `builder`, and LOGSPY turned on.

## The back button

The system back button closes the top LOGSPY layer first (sheet, request detail, then viewer) and only then goes to your app. One limit: with Android's predictive back gesture, on a page you pushed, the page's own transition takes the gesture and pops that page while the viewer stays open.

## The floating button

A round button with the letters `LS`. It shows:

- a coloured dot for the connection: green for online, amber for connecting, red for offline, grey for off;
- a red badge with the error count (`99+` above 99).

Drag it. It snaps to the left or right edge and remembers where you left it. Tap it to open the LOGSPY sheet.

To hide the button and open the viewer from your own menu, set `showFloatingButton: false` in `LogSpyConfig` and call `LogSpy.openViewer()`. See [Configuration](configuration.md).

## The LOGSPY sheet

| Item | What it does |
| ---- | ------------ |
| Status line | `Connected to <server>`, `Connecting…`, `Offline, retrying` or `LOGSPY is not connected`. |
| Project, Room, LOGSPY | Your project name, the room id on the server and the LOGSPY version. |
| Copy debug link | Copies the panel link for this device. Disabled until the room exists. |
| Track this device | Switch. The same one the panel has. Off means nothing is captured. |
| Keep logs on this device | Switch. The viewer and uploads need it on. |
| View logs | Opens the viewer. |
| Settings | What the device keeps (below). |
| Upload logs | Opens the upload sheet. Disabled with "(nothing yet)" until there is something to upload. See [Recordings](recordings.md). |
| Start recording | Starts a recording. While it runs, the sheet shows its time with Save and Cancel, and the floating button shows a red ring. |
| Actions | The actions the app added with `LogSpy.addAction`. Tap one to run it. |
| Logs from the last run | Upload or discard what the previous run left. Only with `keepLastRun`. |

### Settings

- **Keep logs on this device.** Off means nothing is kept for the viewer or for uploads. The web panel still gets everything while connected.
- **Console levels to keep.** Debug, Log, Info, Warning, Error.
- **Request kinds to keep.** API calls (JSON, text, forms), Images, Audio, video and fonts, Everything else.

Settings are saved on the device with `shared_preferences`.

## The viewer

The viewer is full screen on a phone and a centred panel when the window is 720 logical pixels wide or more. It has six tabs:

| Floating `LS` button | Console tab | Errors & stack traces |
| :---: | :---: | :---: |
| ![Floating LS debug button with green online indicator](assets/app-button.png) | ![On-device viewer Console tab](assets/viewer-console.png) | ![On-device viewer Errors tab with expanded stack traces](assets/viewer-errors.png) |

| Network tab | Request detail (redacted) |
| :---: | :---: |
| ![On-device viewer Network tab with 200, 404 and 201 rows](assets/viewer-network.png) | ![On-device viewer Request detail with the authorization header redacted](assets/viewer-request.png) |

| Tab | Shows |
| --- | ----- |
| Console | `print`, `debugPrint`, `LogSpy.log` and Talker lines, with level colours. Maps and lists can be expanded in the panel. |
| Network | Requests from Dio, `package:http`, `HttpClient` and images. Tap one for the details. |
| Routes | Pushes, pops, replaces and removes, for pages, dialogs and sheets. |
| Errors | Flutter errors and uncaught errors, with stack traces. |
| Storage | `SharedPreferences` values, read-only. |
| System | Device, OS, app version and screen, then LOGSPY's own messages. |

Every tab has a search box. The Console tab has level chips: All, debug, log, info, warn, error. The Network tab has All, Failed and Pending.

The viewer keeps the newest 2,000 console lines, 1,000 requests and 500 route steps. The oldest are dropped.

### Toolbar

| Button | Does |
| ------ | ---- |
| Copy all | Copies the current tab as text, after search and filters. |
| Download this tab | Saves the current tab as a text file. |
| Download HAR | On the Network tab. Saves the requests shown as a `.har` file for Chrome DevTools, Charles or Proxyman. |
| Download all | Saves every tab and LOGSPY's messages in one text file. |
| Clear | Clears the console, requests, routes and errors. Not available on Storage and System. |

Long-press a console line to start selecting lines. Tap more lines, then choose Copy to copy only those.

### A request

The detail page shows General, Request headers, Request body, Response headers and Response body. Long bodies are cut for display after 200,000 characters. A WebSocket shows its messages, with an arrow for sent and received. Two buttons copy text:

- **Copy cURL** copies a `curl` command that repeats the request. Redacted headers stay redacted.
- **Copy request and response** copies everything about the call.

### Where downloads go

| Platform | Result |
| -------- | ------ |
| Web | A browser download of a `.txt` file. |
| Linux | The file is saved in `~/Downloads` and the path is shown. |
| Android, iOS, macOS, Windows | The system share sheet, through `share_plus`. |

## Theme

The viewer has its own dark theme. It does not use your app's theme unless you ask for it. [Customize the UI](customization.md) shows how to change its colours, texts, button, tabs and menu, or to make it follow your app's theme.
