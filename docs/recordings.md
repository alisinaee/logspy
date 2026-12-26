# Recordings

A recording is a copy of what the device logged and requested, uploaded to the server with a note. Anyone on the team can open it in the panel later, even when the device is off.

## In short

A tester sends the logs from the phone. No cable, no open panel, and nothing to start before the bug. The app needs `LOGSPY_SERVER`.

![A tester uploads the logs from the phone, also after a crash on the next start, and the team replays them step by step in the web panel later](assets/upload-replay.svg)

On the phone:

1. Tap the floating **LS** button.
2. Tap **Upload logs**.
3. Edit the title and write a note. The note is required.
4. Tap **Upload**.

In the panel, later:

1. Open **Recordings** and open the upload.
2. Read its console, network, routes and system details.
3. Press **Play** to go through it step by step.

![Manual recordings and keepLastRun crash uploads flowing to POST /api/v1/log/upload for team replay](assets/remote-control-flow.svg)

There are two ways to make one:

- **Record a bug.** Start a recording, reproduce the bug, save it. The recording holds only that part. Do it from the panel, from the LOGSPY sheet on the device, or in code. See [Track, record and act](remote-control.md#record-a-bug).
- **Upload what is already there.** The device always keeps its latest logs, so you can [upload them](#upload-from-the-device) after something went wrong.

## Upload from the device

This needs a server (`LOGSPY_SERVER`). Nobody has to have the panel open.

1. Reproduce the problem with LOGSPY on and **Keep logs on this device** switched on (it is on by default).
2. Tap the floating button, then **Upload logs**.
3. Edit the **Title** if you like. The default is `Recording HH:mm`, in the time zone you set in `LogSpyConfig`.
4. Write a **Note**. It is required. Say what others should look for.
5. Tap **Upload**. On success the sheet says `Uploaded N items`, and the device starts a new recording. You can close the sheet meanwhile: a message then tells how it ended.

If the upload fails, the sheet shows the reason and says `Your logs are still on the device. Try again.` Nothing is lost.

**Upload logs** is disabled, with the label "(nothing yet)", until the recording holds at least one console line or request.

The note is sent to the server as the recording's remark. The title becomes the log title.

## Logs from the last run

When an app crashes, its logs are gone with it. Turn on `keepLastRun` (or `--dart-define=LOGSPY_KEEP_LAST_RUN=true`) and LOGSPY keeps the end of each run on the device.

After the next start, the LOGSPY sheet shows **Logs from the last run** with **Upload** and **Discard**. In code:

```dart
final last = LogSpy.lastRun; // read just after the app starts
if (last != null && last.endedWithError) {
  await LogSpy.uploadLastRun(note: 'Crashed on ${last.endedAt}');
}
```

It keeps up to 500 items, written every few seconds and at once after an error. On the web all tabs share one copy. It is off by default because it writes to the device's storage; the text is redacted first.

## Replay in the panel

Open the panel and go to the **Recordings** page. Each upload is listed with its title and note. Open one. The phone can be off.

The tabs show what the device saw:

- **Console:** log lines and errors.
- **Network:** requests, with headers and bodies.
- **Routes:** the [flow map](features.md#screens) of the screens, dialogs and sheets.
- **System:** device and app details.

To replay it, use the bar above the tabs, and open **Routes** to follow it on the flow map:

- **Play** goes through the recording step by step. **Previous step** and **Next step** move one step.
- The speed button switches between 0.5x, 1x, 2x and 4x.
- **Sync to step**, on Console and Network, shows only the logs and requests up to the current step.

The flow map and its replay need a LOGSPY server 1.4.0 or newer.

An agent can read the same recordings through `list_recordings` and `get_recording` in [logspy_mcp](agents.md).

## What is kept

The device keeps a rolling buffer of what it recorded since the last upload (or since start):

| Item | Kept |
| ---- | ---- |
| Console lines, including errors | Yes, if the level is allowed in Settings. |
| Network requests | Yes, once they are finished. The request-kind filter in Settings does not apply. |
| Route steps | Yes, as the same console markers the panel's Routing tab reads. |
| System details | Yes, once at the start. |
| Storage | No. |

Caps, whichever is reached first:

- 5,000 items.
- 40,000,000 characters of encoded data across all items.

When a cap is reached, the oldest items are dropped first. The newest item is always kept.

Other points:

- Turning **Keep logs on this device** off stops adding to the buffer. A recording you started is still kept in full.
- While tracking is off, nothing is added.
- `LogSpy.pause()` stops adding to the buffer.
- The viewer's **Clear** button does not empty the recording buffer. A successful upload removes what it sent. System info stays for later recordings, and anything logged while the upload was running goes into the next one.
- Bodies follow `maxBodyBytes` and the redaction in [Configuration](configuration.md). Anything the device sent to the panel can be in a recording. See [Security](security.md).

The last item of an upload is a `meta` item with the device name, title, current route (empty while the app has paused LOGSPY), start and end times, log title and note.

## How it is sent

The device sends one `POST /api/v1/log/upload` as `multipart/form-data`. The query holds `project`, `title`, `deviceId`, `userAgent`, `logTitle` and `remark`. The file field is named `log` and the file is named `<time in ms>.json`. The upload fails when it does not finish in 60 seconds, and only one runs at a time.

The file is a JSON array of items `{ type, timestamp, data }`. This is the panel's recording format, so the panel's recording viewer reads it unchanged.

### Compression

| Platform | `data` of each item |
| -------- | ------------------- |
| Android, iOS, macOS, Windows, Linux | zlib-deflated JSON, sent as a Latin-1 string. |
| Web | The plain JSON object. The web build has no zlib, and the panel reads both forms. |

Web uploads are therefore larger.
