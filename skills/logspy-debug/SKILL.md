---
name: logspy-debug
description: Reads a running Flutter app's live console, errors, failed network calls, navigation and uploaded recordings from a LOGSPY server through the logspy_mcp tools, to find the cause of a bug. Use when someone reports a bug on a device or test build that runs LOGSPY, asks what went wrong on a device, or asks to look at a LOGSPY recording.
---

# Debug an app through LOGSPY

You read what a device sends to the LOGSPY server. Everything here is read-only:
never ask the device to run code and never change anything on it.

## 0. Tools

You need the `logspy_mcp` MCP server. If its tools (`list_devices`,
`read_console`, ...) are missing, tell the user how to add it and stop:

```bash
dart pub global activate logspy_mcp
claude mcp add logspy -- logspy_mcp --server <host:port>
# add --password <panel password> if the panel asks for one
```

## 1. Find the device

Call `list_devices`. Pick the device by project, title, OS and "device
connected: true". If several match, ask the user which one, quoting their
titles and OS. For a past session, use `list_recordings` and `get_recording`
instead of steps 2 to 4.

## 2. Errors first

`read_errors` for the device. Note the first error in time, not only the last:
later errors are often caused by the first.

## 3. Then failed requests

`read_network` with `failed_only: true`. For each request near the first error,
call `get_request` to see headers, bodies and the cURL command. Look for 401/403
(auth), 4xx bodies with a server message, 5xx, and status 0 (no connection,
TLS, CORS on web).

## 4. Then how the user got there

`read_routes` shows the screens, dialogs and sheets in order. `read_console`
with a `search` term or `level: warn` fills the gaps around the error time.
`read_system` gives the app version, OS and device when the bug looks
device-specific.

## 5. Report

Write a short diagnosis:

1. What happened, in one or two sentences.
2. Evidence: the log lines and the request (method, URL, status, the relevant
   part of the body), with times.
3. The likely cause and where in the code to look.
4. A cURL command to reproduce the request, if one is relevant. Remove tokens
   and cookies before showing it; LOGSPY already hides the standard auth
   headers as `<redacted>`.

Do not paste secrets, personal data or whole response bodies into the report.
