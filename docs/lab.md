# LOGSPY Lab

LOGSPY Lab shows what a device would send under a set of settings, without a phone or live traffic. It runs the same redaction, body limit and capture code as the SDK on built-in samples or on your own.

- **Web panel:** `http://<host:port>/#/lab`, or `logspy lab open`.
- **Command line:** `logspy lab run`.
- **AI agents:** the read-only `simulate_settings` tool.

> Lab comes with the next release.

## What it proves

A result says: with these settings, and these app limits, this input would be sent like this. A planted secret is reported as `hidden`, `visible` or `not sent`.

It does not say that your app sends no secrets:

- It only sees the samples. Real traffic can have other names and shapes.
- It does not run your `redactor` or `consoleRedactor` code.
- It assumes the app sets no limits of its own, unless you give them (`--app`, or `app` in MCP). The web Lab cannot take them.
- A scenario with no visible secret only proves that for its own values.

## Built-in scenarios

| Scenario | What it has |
| --- | --- |
| `login-auth` | A login with a bearer token, cookies, a password, an OTP and new tokens. |
| `payment-pii` | A checkout with a card number, CVV, IBAN, phone numbers and an Iranian national id. |
| `large-response` | A 1.5 MB JSON answer. |
| `console-talker` | `print`, `debugPrint`, Talker and logged maps with secrets. |
| `uncaught-error` | An exception that quotes a URL with a password and a token. |
| `app-storage` | Stored values with secret names, a JSON value and LOGSPY's own keys. |
| `noisy-endpoints` | Health checks, analytics, a product and an image. |
| `navigation-routes` | A password-reset deep link with tokens. |
| `big-upload` | A 3 MB upload, over the body limit. |
| `websocket-chat` | A chat socket with a token, a card number and a burst of messages. |
| `form-login` | A url-encoded form with a cookie answer. |
| `offline-queue` | Large answers while no panel is connected. |
| `log-flood` | 6000 console lines at once. |

The scenarios plant secrets that the default rules do not all find, such as phone numbers. That is the point: add rules and see them turn `hidden`.

## In the web panel

1. Open the Lab, or press **Test in Lab** on the Settings page to bring your unsaved draft.
2. Change a few settings under **Quick Inline Tweaks**, or go back to Settings for all of them.
3. Read the results, switch between **draft** and **published**, and look at the phone preview.
4. Paste your own request, console line, error, stored value or route under **Custom Payload Tester**, with the values that must not be sent.
5. **Try on a device** puts the draft on one connected device; see [Try a change on one device](admin-panel.md#try-a-change-on-one-device).
6. **Apply & Publish to Server** saves the draft for every device.

## From the command line

```bash
logspy lab run --offline                       # every scenario, app defaults
logspy lab run payment-pii --offline           # one scenario
logspy lab run --scenario payment-pii --set privacy.keys=iban --compare
logspy lab run --settings draft.json --compare
logspy lab run --project shop --compare         # what devices of "shop" get
logspy lab run --offline --url https://api.example.com/pay \
  --body '{"iban":"TEST-IBAN-1234"}' --secret TEST-IBAN-1234
logspy lab run --offline --text "session 12345abc opened" --secret 12345abc
logspy lab open --print                        # only print the /#/lab address
```

Without `--offline`, and with a server set up, the run starts from the server's global settings, or with `--project` from what devices of that project get; `--settings` and `--set` go on top. `--compare` also runs the server settings alone.

- `--settings` takes a JSON object such as `{"privacy":{"keys":["iban"]}}`, the panel's **Export JSON** file, or the output of `logspy settings get --json`; see [Settings files](cli.md#settings-files). With `--project`, an export's global settings and that project are joined.
- `--app` takes the app's own limits by `LogSpyCapture` field name, such as `{"storage": false, "redactBodyKeys": ["password"], "maxBodyBytes": 65536}`. A list replaces the default list.
- `--header "Name: Value"`, `--method`, `--body` and `--url` make your own request; `--text` makes your own console line.
- `--json` prints every item with its input, what is sent and the state of each secret.

Your own samples stay on your machine. The command only reads the settings from the server, and with `--offline` it contacts nothing. In the web panel they stay in the browser.

## In CI

`lab run` exits with 1 when a planted secret is visible, so a job fails when the settings stop hiding it. Every error, such as a wrong key, a missing file or an unreachable server, exits with 2, and wrong usage with 64. Put the settings you care about in a file and your own samples in the job:

```yaml
- run: dart pub global activate logspy_cli
- run: |
    logspy lab run --offline --settings logspy-settings.json \
      --url https://api.example.com/pay \
      --body '{"iban":"TEST-IBAN-1234","total":10}' \
      --secret TEST-IBAN-1234
```

with `logspy-settings.json`:

```json
{ "privacy": { "keys": ["iban"] } }
```

Use made-up values, never real secrets.

To check what is published instead, drop `--offline` and `--settings`, pass `--server`, and set `LOGSPY_PASSWORD` when the server has a password.

## From AI agents

`simulate_settings` takes `scenario`, `draft` (or `overrides`), `app`, `text`, `url`, `method`, `body`, `headers`, `secrets` and `compare_with_server`. It changes nothing.

See also: [Admin Panel](admin-panel.md), [Settings reference](settings-reference.md), [Security and privacy](security.md), [Command line](cli.md) and [AI agents](agents.md).
