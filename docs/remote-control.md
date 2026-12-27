# Track, record and act from the panel

From the panel, a tester can switch log tracking on for one device, record a bug, and run actions your app offers. Nobody touches the device. This page needs LOGSPY 1.1.0 or later in the app and in the server.

![On-demand fleet tracking persisted across restarts, manual bug recordings and keepLastRun crash recovery uploads, whitelisted app actions, and authority precedence](assets/remote-control-flow.svg)

## Track only the devices you need

By default LOGSPY captures from the start. With many devices, start them quiet and switch on the ones you want:

```bash
flutter run --dart-define=LOGSPY_ENABLED=true \
  --dart-define=LOGSPY_SERVER=192.168.1.20:6752 \
  --dart-define=LOGSPY_TRACKING=on-demand
```

or in code, `LogSpyConfig(tracking: LogSpyTracking.onDemand, ...)`.

- The device connects and shows in the device list as **Not tracking**. It captures, keeps and sends no logs.
- Switch **Tracking** on in the panel, on the device's card or inside the device. Logs start at once.
- The choice is saved on the device. After a restart, tracking is still on, so you also see start-up problems.
- **Track all shown** and **Stop all shown** do the same for every device that matches your search and filters.

A tester who holds the device can use the same switch, **Track this device**, in the LOGSPY sheet.

While tracking is off the device still sends its name, the user you set with `identify`, and its system details.

In `LogSpyTracking.always`, the default, the switch works too, but it is not remembered. The next start captures again.

## Know whose device it is

```dart
LogSpy.identify('u_82', traits: {'name': 'Sara', 'plan': 'pro'});
LogSpy.identify(null); // on sign-out
```

The user shows on the device's card, and the panel's search finds it. LOGSPY keeps up to 10 traits. The id and each value are cut to 80 characters.

Everyone who can open the device list sees them. Use an internal id, not a phone number or an email address.

## Record a bug

1. Tap **Start recording** on the device's card. Tracking turns on if it was off, and earlier logs are left out.
2. Reproduce the bug. The card shows how long the recording has been running.
3. Tap **Save recording** and write a note. The device uploads the recording, and it appears on the **Recordings** page.

**Cancel recording** ends it without uploading. If an upload fails, the recording goes on and you can save again.

The same buttons are in the LOGSPY sheet on the device, and in code:

```dart
LogSpy.startRecording();
final items = await LogSpy.saveRecording(note: 'Total is wrong after a coupon');
LogSpy.cancelRecording();
```

`saveRecording` throws a readable error when the upload fails, and keeps the recording. See [Recordings](recordings.md) for what a recording holds.

## Run actions in the app

Give testers buttons for the things they ask you for:

```dart
LogSpy.addAction('Clear cache', () => cache.clear());
LogSpy.addAction('Go to checkout', () {
  navigatorKey.currentState?.pushNamed('/checkout');
});
LogSpy.addAction('Feature flags', () => flags.toJson());
```

They show in the device's **Actions** menu in the panel, and in the LOGSPY sheet. What the function returns is shown to the tester, and an error is shown as a failure.

- Names ignore case. A second action with the same name replaces the first.
- The panel lists the first 20 actions. A name is cut to 40 characters.
- An action that takes more than 30 seconds is reported as still running. It is not stopped.
- Do not return a future that ends only when a page closes, such as the one from `Navigator.push`.
- `LogSpy.removeAction('Clear cache')` removes one.

Only actions you add can run. LOGSPY never runs code sent from the panel.

## Commands

The panel's buttons send short text commands. You can type them in the console of an open device too:

| Command | Does |
| ------- | ---- |
| `/help` | Lists the commands and the app's actions. |
| `/status` | Shows tracking, recording, user and route. |
| `/tracking on`, `/tracking off` | Starts or stops capture on this device. |
| `/record start` | Starts a recording. |
| `/record save <note>` | Uploads the recording. The note is required. |
| `/record cancel` | Ends the recording without uploading. |
| `/actions` | Lists the app's actions. |
| `/run <name>` | Runs an action. |
| `/screenshot` | Takes a PNG screenshot, when the app set `allowScreenshot: true`. |
| `/perf` | Shows the latest FPS, jank, memory and startup marks (needs `capture.performance`). |
| `/mock list`, `/mock add <json>`, `/mock remove <id>`, `/mock clear` | Manages mock network rules. Changing them needs `allowNetworkMock: true`. |
| `/storage set <key> <value>`, `/storage del <key>` | Edits `SharedPreferences`, when the app set `allowStorageEdit: true`. |
| `/settings` | Shows the version of the server settings in use, the overrides and what was left out. |
| `/settings reload` | Reads the settings from the server again. |
| `/settings try <json>`, `/settings try off` | Tries draft settings on this device, or ends the trial. See [Try a change on one device](admin-panel.md#try-a-change-on-one-device). |

`/help`, `/status`, `/perf` and `/settings` also work with remote control off. The settings commands need LOGSPY 1.2.0 or later.

The answer goes only to the panel that asked.

## Who is in charge

- **The app's pause wins.** After `LogSpy.pause()` nothing is captured until `LogSpy.resume()`, whatever the panel says. Use it around card and password screens.
- **A room secret covers control too.** A device with `LOGSPY_SECRET` asks for the secret before it takes a command.
- **You can turn control off.** With `LogSpyConfig(remoteControl: false)` or `LogSpyConfig.fromEnvironment(remoteControl: false)`, the panel shows no switches and the commands that change something answer `This app has turned remote control off.` Reading logs still works.

Anyone who can open your panel can use these controls, so keep a password on the server. See [Security](security.md).

## Older versions

A device with LOGSPY 1.0 in the app shows no controls, and still works as before. An older server shows new devices without the controls.
