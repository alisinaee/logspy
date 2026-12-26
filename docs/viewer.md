# On-device viewer

The viewer shows what LOGSPY recorded on the phone itself, so a tester can read logs and send them without a laptop. It needs `LogSpy.overlay` as the app's `builder`, and LOGSPY turned on.

## Without a server

`LOGSPY_ENABLED=true` is enough for the viewer. With no `LOGSPY_SERVER`, LOGSPY opens no connection and sends nothing. The sheet says **On this device only**, and leaves out what needs a server: recording, uploads, the room and the debug link. Add `LOGSPY_SERVER` to get them back and to watch the device in a browser. See [Getting started](getting-started.md).

## The back button

The system back button goes back one step in LOGSPY first: from Settings or Upload to the sheet, from a request or from selecting lines to the list, then out of the viewer. Only then it goes to your app. One limit: with Android's predictive back gesture, on a page you pushed, the page's own transition takes the gesture and pops that page while the viewer stays open.

On a keyboard, Escape does the same as Back. While LOGSPY is open, Tab moves between its own controls; after that the focus is where it was in your app.

## The floating button

A round button with the letters `LS`. It shows:

- a coloured dot for the connection: green for online, amber for connecting, red for offline, grey for off;
- a red badge with the number of errors you have not seen on the Errors tab (`99+` above 99). Opening that tab clears it.

Drag it. It snaps to the left or right edge and remembers where you left it. Tap it to open the LOGSPY sheet.

To hide the button and open the viewer from your own menu, set `showFloatingButton: false` in `LogSpyConfig` and call `LogSpy.openViewer()`. See [Configuration](configuration.md).

## The LOGSPY sheet

| Item | What it does |
| ---- | ------------ |
| Status line | `Connected to <server>`, `Connecting…`, `Offline, retrying`, `LOGSPY is not connected`, or `On this device only` when no server is set. |
| Project, Room, LOGSPY | Your project name, the room id on the server and the LOGSPY version. |
| Copy debug link | Copies the panel link for this device. Disabled until the room exists. The link stays the same when the app restarts, for 24 hours. On the web this goes for a reload of the tab. With a room secret it opens the device list, which asks for the secret. |
| Track this device | Switch. The same one the panel has. Off means nothing is captured. |
| Keep logs on this device | Switch. The viewer and uploads need it on. |
| View logs | Opens the viewer. |
| View 3 new errors | Opens the viewer on the Errors tab. With no new errors it says `View 3 errors`. Only when errors are kept and the tab is there. |
| Settings | What the device keeps (below). |
| Upload logs | Sends the latest logs to your server with a note, for the team to replay. Needs a server. Disabled with "(nothing yet)" until there is something to upload. See [Recordings](recordings.md). |
| Start recording | Starts a recording. While it runs, the sheet shows its time with Save and Cancel, and the floating button shows a red ring. |
| Actions | The actions the app added with `LogSpy.addAction`. Tap one to run it. |
| Logs from the last run | Upload or discard what the previous run left. Only with `keepLastRun`. |

### Settings

- **Keep logs on this device.** Off means nothing is kept for the viewer or for uploads. The web panel still gets everything while connected.
- **Console levels to keep.** Debug, Log, Info, Warning, Error.
- **Request kinds to keep.** API calls (JSON, text, forms), Images, Audio, video and fonts, Everything else.

Settings are saved on the device with `shared_preferences`.

## The viewer

The viewer is full screen on a phone and a centred panel when the window is at least 720 logical pixels wide and 480 high. It has six tabs. Where they do not all fit, swipe or drag the row:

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

Every tab has a search box, and the search stays when you change tabs. While you search, the number on a tab says how many matches it has. The Console tab has level chips: All, debug, log, info, warn, error. The Network tab has All, Failed and Pending.

The newest entry is on top. When you scroll down, open a line or select lines, the list stays as it is, and a button above it says how much is new. Tap it, or go back to the top, to follow the newest entries again.

The viewer keeps the newest 2,000 console lines, 1,000 requests and 500 route steps. The oldest are dropped. Errors are also kept apart, up to 500, so other lines do not push them out.

### Toolbar

| Button | Does |
| ------ | ---- |
| Copy all | Copies the current tab as text, after search and filters. |
| Download this tab | Saves the current tab as a text file. |
| Download HAR | On the Network tab. Saves the requests shown as a `.har` file for Chrome DevTools, Charles or Proxyman. |
| Download all | Saves every tab and LOGSPY's messages in one text file. |
| Clear all logs | Clears the console, requests, routes and errors, on every tab. The message that follows has **Undo** for a few seconds. Not available on Storage and System. |

Long-press a console line to start selecting lines. Tap more lines, then choose Copy to copy only those.

### A request

The detail page shows General, then the bodies of the response and the request, then their headers. Each body has a button that copies all of it. A long one shows its first lines until you tap **Show all**, which shows up to 200,000 characters. A card without anything in it is left out, unless you would look for it there. A WebSocket is listed as `WS`, with `Open` or the code it was closed with, such as `Closed 4000`, in place of a status. Its page shows the messages, with an arrow for sent and received. Two buttons copy text:

- **Copy cURL** copies a `curl` command that repeats the request. Redacted headers stay redacted. A body that LOGSPY did not keep is left out, and a comment under the command says so. A multipart form names its files, so run the command in the folder that has them.
- **Copy request and response** copies everything about the call.

### Where downloads go

| Platform | Result |
| -------- | ------ |
| Web | A browser download of a `.txt` file. |
| Linux | The file is saved in `~/Downloads` and the path is shown. |
| Android, iOS, macOS, Windows | The system share sheet, through `share_plus`. |

## Theme

The viewer has its own dark theme. It does not use your app's theme unless you ask for it. [Customize the UI](customization.md) shows how to change its colours, texts, button, tabs and menu, or to make it follow your app's theme.
