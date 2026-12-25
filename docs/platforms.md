# Platforms

LOGSPY runs on Android, iOS, web, macOS, Windows and Linux. This page says what `dart run logspy:setup` changes on each platform, why, and how to make the same edits by hand.

`setup` shows every change first and asks before writing. It changes nothing that is already right, so you can run it again at any time. `dart run logspy:setup --check` only reports.

| Platform | What changes |
| -------- | ------------ |
| Android | `INTERNET` permission in the main manifest. Plain `http` allowed in the debug and profile manifests only. |
| iOS | `NSLocalNetworkUsageDescription` and `NSAllowsLocalNetworking` in `Info.plist`. A per-host exception only for a named host over `http`. |
| macOS | `com.apple.security.network.client` in both entitlement files, and `NSAllowsLocalNetworking` in `Info.plist`. |
| Web | Nothing. |
| Windows, Linux | Nothing. |

## Android

**Why.** The app needs the `INTERNET` permission to reach the server. Android 9 and later block plain `http` by default, so debug and profile builds must allow it. Release builds must not.

`setup` adds the permission to `android/app/src/main/AndroidManifest.xml`. It creates `android/app/src/debug/AndroidManifest.xml` and `android/app/src/profile/AndroidManifest.xml` if they are missing, and sets `usesCleartextTraffic="true"` in them.

If the main manifest already says `usesCleartextTraffic="true"`, setup warns you: release builds then allow plain `http` too. Move the attribute to the debug and profile manifests.

If the main manifest sets it to anything else, the Android manifest merger rejects the two different values. Setup then also adds `tools:replace="android:usesCleartextTraffic"` (and `xmlns:tools`) to the debug and profile manifests:

```xml
<manifest xmlns:android="http://schemas.android.com/apk/res/android"
    xmlns:tools="http://schemas.android.com/tools">
    <application
        android:usesCleartextTraffic="true"
        tools:replace="android:usesCleartextTraffic"/>
</manifest>
```

A debug or profile manifest that uses a placeholder (`${...}`) or a resource (`@bool/...`) for the attribute is left unchanged. Setup asks you to check that it is `true` in those builds.

By hand, `android/app/src/main/AndroidManifest.xml`:

```xml
<uses-permission android:name="android.permission.INTERNET"/>
```

`android/app/src/debug/AndroidManifest.xml` and `android/app/src/profile/AndroidManifest.xml`:

```xml
<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <uses-permission android:name="android.permission.INTERNET"/>
    <application android:usesCleartextTraffic="true"/>
</manifest>
```

If your server uses `https`, you do not need cleartext at all. Pass `--ssl` to setup and `LOGSPY_SSL=true` to the app.

The Android emulator reaches your computer at `10.0.2.2`.

## iOS

**Why.** Since iOS 14 an app must explain why it talks to devices on the local network, and App Transport Security blocks plain `http`.

`setup` edits `ios/Runner/Info.plist`:

- `NSLocalNetworkUsageDescription`, with the text "Connects to the LOGSPY debug server on your network." An existing text is kept.
- `NSAppTransportSecurity` > `NSAllowsLocalNetworking` = `true`. This allows plain `http` to IP addresses, `.local` names and single-label host names.

If `NSAllowsArbitraryLoads` is already `true`, plain `http` is allowed and setup adds nothing under `NSAppTransportSecurity`, on iOS and macOS. Adding `NSAllowsLocalNetworking` would make the system ignore `NSAllowsArbitraryLoads` and block the app's own `http` requests.

When you pass `--server` with a named host such as `logspy.example.com` and not `--ssl`, `NSAllowsLocalNetworking` is not enough. Setup then adds `NSExceptionDomains` > `<host>` > `NSExceptionAllowsInsecureHTTPLoads` = `true`. `Info.plist` is shared by release builds, so **that exception ships in release too**. Setup warns about this. Remove it before you publish, or put TLS on the server and use `--ssl`.

By hand, `ios/Runner/Info.plist`:

```xml
<key>NSLocalNetworkUsageDescription</key>
<string>Connects to the LOGSPY debug server on your network.</string>
<key>NSAppTransportSecurity</key>
<dict>
    <key>NSAllowsLocalNetworking</key>
    <true/>
</dict>
```

On a real device, iOS asks "Allow local network access" the first time. If you tapped Don't Allow, turn it on in Settings, Privacy, Local Network.

## macOS

**Why.** Sandboxed macOS apps cannot open outgoing connections unless the entitlement is set. A new Flutter macOS app has the server entitlement only.

`setup` adds `com.apple.security.network.client` to `macos/Runner/DebugProfile.entitlements` and `macos/Runner/Release.entitlements`, and `NSAppTransportSecurity` > `NSAllowsLocalNetworking` to `macos/Runner/Info.plist`. It does not add the local network usage text on macOS.

By hand, in both entitlement files:

```xml
<key>com.apple.security.network.client</key>
<true/>
```

And in `macos/Runner/Info.plist`:

```xml
<key>NSAppTransportSecurity</key>
<dict>
    <key>NSAllowsLocalNetworking</key>
    <true/>
</dict>
```

Setup adds the key to both files so that a profile or release build with LOGSPY on can connect too.

## Web

Setup changes nothing. Three things matter:

1. **https pages need an https server.** A page served over `https` cannot open a plain `ws://` socket or call `http://` (mixed content). LOGSPY turns SSL on by itself when the page is served over `https`. The server must then really speak TLS. Set `LOGSPY_SSL=true` to force it, or `LOGSPY_SSL=false` to force it off.
2. **CORS.** The browser sends the page's origin to the server. The server must answer `Access-Control-Allow-Origin` with `*` or with your page's origin. Test it with `dart run logspy:doctor --server host:port --origin https://your-page.example`. The default origin is `http://localhost:8080`.
3. **No `dart:io`.** On the web there is no `HttpClient`, so LOGSPY cannot see every request. Requests made through Dio with `logspy_dio`, or through `LogSpyHttpClient`, are recorded. Plain `package:http` calls and `Image.network` are not recorded on the web unless you wrap them. The viewer's Network tab says so while it is empty.

Other web notes:

- The device OS shown in the panel comes from the browser's user agent. The `LogSpyConfig.capture.ioHttpClient` switch has no effect.
- Recordings are sent as plain JSON, because the web build does not compress them. See [Recordings](recordings.md).
- The viewer's download button starts a browser download of a text file.

## Windows and Linux

Setup changes nothing. Desktop apps can open outgoing connections without any entitlement.

- On Windows, if the server runs on another Windows machine, the firewall there must allow port 6752.
- On Linux, the viewer's download button saves the file to `~/Downloads` and shows the path. On the other native platforms it opens the system share sheet, through `share_plus`.
- Console, errors, `HttpClient` capture and `package:http` capture work as on mobile.

## All platforms

- Requests to the LOGSPY server itself are never recorded.
- `dart run logspy:setup` also checks that `pubspec.yaml` lists `logspy` and that `lib/main.dart` contains `LogSpy.run` or `LogSpy.init`. If not, it prints the lines to add. It also says when nothing in `lib/` uses `LogSpy.overlay` (the button and the viewer) or `LogSpy.navigatorObserver` (the pages). Both are optional, so `--check` does not fail on them.
- After you change platform files, do a full restart. Hot reload does not pick them up.
