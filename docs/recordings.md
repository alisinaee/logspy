# Recordings

A recording is a copy of what the device logged and requested, uploaded to the server with a note. Anyone on the team can open it in the panel later, even when the device is off.

## Upload from the device

1. Reproduce the problem with LOGSPY on and **Keep logs on this device** switched on (it is on by default).
2. Tap the floating button, then **Upload logs**.
3. Edit the **Title** if you like. The default is `Recording HH:mm`, in the time zone you set in `LogSpyConfig`.
4. Write a **Note**. It is required. Say what others should look for.
5. Tap **Upload**. On success the sheet says `Uploaded N items`, and the device starts a new recording.

If the upload fails, the sheet shows the reason and says `Your logs are still on the device. Try again.` Nothing is lost.

**Upload logs** is disabled, with the label "(nothing yet)", until the recording holds at least one console line or request.

The note is sent to the server as the recording's remark. The title becomes the log title.

## Where it appears

Open the panel and go to the **Recordings** page. Recordings are listed with their title and note. Open one to replay the console, network, routes and system details as the device saw them. An agent can read the same recordings through `list_recordings` and `get_recording` in [logspy_mcp](agents.md).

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

- Turning **Keep logs on this device** off stops adding to the buffer.
- `LogSpy.pause()` stops adding to the buffer.
- The viewer's **Clear** button does not empty the recording buffer. A successful upload removes what it sent. System info stays for later recordings, and anything logged while the upload was running goes into the next one.
- Bodies follow `maxBodyBytes` and the header redaction in [Configuration](configuration.md). Anything the device sent to the panel can be in a recording. See [Security](security.md).

The last item of an upload is a `meta` item with the device name, title, current route, start and end times, log title and note.

## How it is sent

The device sends one `POST /api/v1/log/upload` as `multipart/form-data`. The query holds `project`, `title`, `deviceId`, `userAgent`, `logTitle` and `remark`. The file field is named `log` and the file is named `<time in ms>.json`. The request times out after 60 seconds.

The file is a JSON array of items `{ type, timestamp, data }`. This is the panel's recording format, so the panel's recording viewer reads it unchanged.

### Compression

| Platform | `data` of each item |
| -------- | ------------------- |
| Android, iOS, macOS, Windows, Linux | zlib-deflated JSON, sent as a Latin-1 string. |
| Web | The plain JSON object. The web build has no zlib, and the panel reads both forms. |

Web uploads are therefore larger.
