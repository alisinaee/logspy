# Customize the UI

Everything LOGSPY shows on the device can look and read like your app: colours, light or dark, texts, the button, the tabs and the menu. Start with one line and change more only if you need it.

```dart
void main() => LogSpy.run(
      () => runApp(const MyApp()),
      config: LogSpyConfig.fromEnvironment(
        ui: const LogSpyUi(title: 'Acme QA', followAppTheme: true),
      ),
    );
```

To change it while the app runs, call `LogSpy.setUi(const LogSpyUi(...))`. What is open updates at once. Call it after LOGSPY has started.

The example app has a **Customize LOGSPY** page with the twelve looks below. Each one is a small file in [`example/lib/looks/`](https://github.com/alisinaee/logspy/tree/main/example/lib/looks) that you can copy.

## Colours

| You want | Write |
| -------- | ----- |
| The app's own colours, light or dark | `LogSpyUi(followAppTheme: true)` |
| Light | `LogSpyUi(theme: LogSpyTheme.light())` |
| Your brand colour | `LogSpyUi(theme: LogSpyTheme.dark(accent: brand))` |
| Colours from a `ColorScheme` | `LogSpyUi(theme: LogSpyTheme.fromColorScheme(scheme))` |
| Any single colour, the corners or the fonts | `theme.copyWith(radius: 8, fontFamily: 'Inter')` |

`light` and `fromColorScheme` adjust text and status colours until they are readable (WCAG AA), whatever accent you pass.

```dart
LogSpyUi(
  theme: LogSpyTheme.dark(accent: const Color(0xFF0F766E)).copyWith(radius: 8),
  title: 'Acme QA',
  logo: const AcmeLogo(),
)
```

## The button

Change the letters, icon, size, first position and opacity. Once someone drags the button, their place wins:

```dart
const LogSpyUi(
  button: LogSpyButton(
    label: 'QA',
    size: 44,
    alignment: Alignment(-1, 0.8), // left edge, near the bottom
    idleOpacity: 0.6,
  ),
)
```

Or draw it yourself. LOGSPY still handles taps, dragging and the remembered place:

```dart
LogSpyUi(
  button: LogSpyButton(
    builder: (context, state) => Chip(label: Text('Debug • ${state.errorCount} errors')),
  ),
)
```

`state` has the connection, the number of errors kept on the device (`errorCount`) and of those not seen on the Errors tab yet (`newErrorCount`, the number on the built-in button), whether the device is tracked, and whether it is recording and since when.

## No button

Hide the button and open the viewer another way:

```dart
const LogSpyUi(
  showButton: false,
  openShortcut: SingleActivator(LogicalKeyboardKey.keyL, control: true, shift: true),
  openWithTwoFingerHold: true,
)
```

`LogSpy.openViewer()` opens it from your own menu.

## Tabs

Choose the tabs and their order, and add your own:

```dart
LogSpyUi(
  tabs: [
    LogSpyTab.network,
    LogSpyTab.errors,
    LogSpyTab.custom(
      id: 'flags',
      label: 'Flags',
      icon: Icons.flag_outlined,
      builder: (context) => const FeatureFlagsList(),
    ),
  ],
)
```

The built-in tabs are `console`, `network`, `routes`, `errors`, `storage` and `system`. Do not open dialogs or push pages from a tab of your own: it sits above the app's Navigator.

## The sheet

Add your own items, and leave out what your testers do not need:

```dart
LogSpyUi(
  menuItems: [
    LogSpyMenuItem(
      label: 'Switch to staging',
      icon: Icons.swap_horiz,
      onTap: () => environment.use('staging'),
    ),
  ],
  hiddenMenuItems: {LogSpyBuiltInItem.settings, LogSpyBuiltInItem.upload},
)
```

Hiding an item only removes it from the sheet. The panel can still turn tracking on and record. To stop that, use [`remoteControl: false`](remote-control.md#who-is-in-charge).

To give the panel a button as well, use [`LogSpy.addAction`](remote-control.md#run-actions-in-the-app).

## Texts and languages

Every text can be changed or translated, in either direction:

```dart
const LogSpyUi(
  strings: LogSpyStrings(viewLogs: 'See the logs', uploadLogs: 'Send to the team'),
)
```

Keep words in braces, such as `{count}`, in your text. LOGSPY fills them in. For a language that reads right to left, set `textDirection: TextDirection.rtl`. Logs, URLs and code stay left to right.

[`strings_fa.dart`](https://github.com/alisinaee/logspy/blob/main/example/lib/looks/strings_fa.dart) is a complete Persian translation to copy or to use as a start, [`strings_es.dart`](https://github.com/alisinaee/logspy/blob/main/example/lib/looks/strings_es.dart) a Spanish one, and [`strings_hi.dart`](https://github.com/alisinaee/logspy/blob/main/example/lib/looks/strings_hi.dart) a Hindi one. The Spanish text was made with AI: corrections from native speakers are welcome.

On the web, Flutter downloads letters it has no font for, so they can show as boxes for a moment. To avoid that, bundle a font and name it: `LogSpyTheme.dark().copyWith(fontFamily: 'Vazirmatn')`.

## The viewer on your own screen

`LogSpyViewer` is the viewer as a widget. It works without `LogSpy.overlay`:

```dart
Scaffold(
  appBar: AppBar(title: const Text('Debug')),
  body: const LogSpyViewer(),
)
```

## The twelve examples

| Look | Shows |
| ---- | ----- |
| Default | LOGSPY as it comes |
| Your brand | Accent, corners, logo and title |
| Light | The light theme |
| Follows the app's theme | Colours from the app's `ColorScheme` |
| Minimal button | A small dot with the error count |
| Pill button | "Debug • 3 errors", with the time while recording |
| My tabs | Another order, a tab for feature flags, two menu items |
| Persian | Every text translated, right to left |
| Spanish | Every text translated |
| Hindi | Every text translated |
| No button | A keyboard shortcut or two fingers |
| Embedded viewer | `LogSpyViewer` on your own screen |

If one of your builders throws, LOGSPY shows the error or the standard part in its place. The app keeps running.
