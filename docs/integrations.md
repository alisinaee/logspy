# Integrations

LOGSPY watches. It never changes a log line, and it never changes a request or a response unless you set `allowNetworkMock: true`. Also, every hook it installs calls the handler that was there before. This page shows how to wire LOGSPY next to Dio, `package:http`, Talker, Sentry, Crashlytics, your own zone, routers and an existing `builder`, and then explains the rules behind it.

![Safe nesting order for LogSpy.run, Sentry, WidgetsFlutterBinding, and runApp; Dio and package:http request claim deduplication; and Talker stream coexistence](assets/integrations-chaining.svg)

## Dio

```bash
flutter pub add logspy_dio
```

```dart
import 'package:logspy_dio/logspy_dio.dart';

dio.interceptors.add(LogSpyDioInterceptor()); // add it last
```

- Add it after your other interceptors, so it records the request as it leaves your app.
- It only reads. It always calls `handler.next`. It never resolves or rejects a call and never adds a header.
- Each retry attempt is its own row. When an interceptor sends the same options again before LOGSPY has seen the first attempt end, that attempt is marked failed with `Sent again by another interceptor`.
- It works next to `talker_dio_logger`, retry, auth and cache interceptors.
- When LOGSPY is off it does nothing.
- On Android, iOS and desktop it marks the request as "will go through `dart:io`", so the `HttpClient` capture does not record it a second time. On web there is no such step.

Dio adapters that do not use `dart:io` (for example `native_dio_adapter` or `cupertino_http`) are covered by the interceptor alone.

### Retrofit

Retrofit is built on Dio. Add `LogSpyDioInterceptor` to the `Dio` instance you pass to the generated client, after your other interceptors:

```dart
import 'package:dio/dio.dart';
import 'package:logspy_dio/logspy_dio.dart';

final dio = Dio()..interceptors.add(LogSpyDioInterceptor());
final api = UserApi(dio, baseUrl: baseUrl);
```

Each request is recorded once on Android, iOS, desktop and web.

## `package:http`

```dart
import 'package:logspy/logspy.dart';

final client = LogSpyHttpClient(http.Client());
```

`LogSpyHttpClient` wraps any `http.Client`. Pass nothing to wrap a new `http.Client()`.

On native platforms, plain `http` calls are recorded anyway through `HttpClient`. The wrapper adds the web platform, and request bodies on every platform. A request is never recorded twice.

The response you get back keeps what the inner client's response had: the final URL after redirects (`BaseResponseWithUrl`), and on native platforms `IOStreamedResponse.detachSocket`. Other types that a client returns as its own subclass of `StreamedResponse` come back as a plain `StreamedResponse`.

### Chopper

Chopper takes an `http.Client`. Pass `LogSpyHttpClient()` to `ChopperClient` so requests are recorded on every platform, including web and request bodies, without duplicates:

```dart
import 'package:chopper/chopper.dart';
import 'package:logspy/logspy.dart';

final chopper = ChopperClient(
  baseUrl: Uri.parse(baseUrl),
  client: LogSpyHttpClient(),
  services: [UserService.create()],
);
```

From logspy_chopper 1.5.1 you can use `LogSpyChopperInterceptor` instead (`flutter pub add logspy_chopper`):

```dart
import 'package:logspy_chopper/logspy_chopper.dart';

final chopper = ChopperClient(
  interceptors: [const LogSpyChopperInterceptor()],
);
```

Do not use both together. In 1.5.0 the interceptor lists each request twice on phones and desktop.

### GraphQL

`logspy_graphql` is a `gql` `Link`:

```bash
flutter pub add logspy_graphql gql_http_link
```

```dart
import 'package:gql_http_link/gql_http_link.dart';
import 'package:gql_link/gql_link.dart';
import 'package:logspy_graphql/logspy_graphql.dart';

final endpoint = Uri.parse('https://api.example.com/graphql');
final link = Link.from([
  LogSpyGraphQLLink(endpoint: endpoint),
  HttpLink(endpoint.toString()),
]);
```

Put it before the link that sends the request.

On phones and desktop, a second `POST` or `GET` row still appears with `HttpLink(useGETForQueries: true)`, or when `endpoint` differs from the URL of `HttpLink`.

### gRPC

`logspy_grpc` is a `ClientInterceptor`:

```bash
flutter pub add logspy_grpc
```

```dart
import 'package:logspy_grpc/logspy_grpc.dart';

final client = GreeterClient( // your generated client
  channel,
  interceptors: [LogSpyGrpcInterceptor(host: 'api.example.com')],
);
```

### Hive

`logspy_hive` shows a Hive box in the panel:

```bash
flutter pub add logspy_hive
```

```dart
import 'package:hive/hive.dart';
import 'package:logspy/integration.dart';
import 'package:logspy_hive/logspy_hive.dart';

final box = await Hive.openBox<dynamic>('settings');
LogSpyIntegration.registerStorageProvider(LogSpyHiveStorageProvider(box: box));
```

The box shows in the Storage view. It reads up to 200 entries (`maxEntries`).

### Drift

`logspy_drift` logs Drift queries:

```bash
flutter pub add logspy_drift
```

```dart
import 'package:drift/drift.dart';
import 'package:logspy_drift/logspy_drift.dart';

QueryExecutor logged(QueryExecutor executor) =>
    executor.interceptWith(LogSpyDriftInterceptor());
```

Pass the result to your database. Queries show as console lines. Arguments are left out unless you set `includeArgs: true`.

## WebSockets

Wrap the channel from `package:web_socket_channel`. It works on every platform:

```dart
import 'package:logspy/logspy.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

final url = Uri.parse('wss://example.com/live');
final channel = LogSpyWebSocketChannel(WebSocketChannel.connect(url), url: url);
```

The socket is one row on the Network tab, with its messages, sent and received. Everything passes through unchanged, and when LOGSPY is off the wrapper only forwards.

- Text is redacted like a body and cut at 20,000 characters. Binary data shows only its size.
- At most 50 messages a second are recorded for one socket. A line says how many were left out.
- The row shows as open once you await `channel.ready` or a message passes.
- Received messages are recorded while your app listens to `channel.stream`.

## Talker

```bash
flutter pub add logspy_talker
```

```dart
import 'package:logspy_talker/logspy_talker.dart';

final talker = Talker();
LogSpyTalker.attach(talker);
```

- LOGSPY listens to `talker.stream`. Talker allows only one `TalkerObserver`, and LOGSPY does not take that place, so your own observer keeps working.
- Calling `attach` twice on the same Talker returns the same link. `link.detach()` stops forwarding.
- Levels: critical and error become `error`, warning becomes `warn`, info becomes `info`, debug and verbose become `debug`. The Talker title becomes the tag.
- Talker also prints every line. LOGSPY drops that printed copy so each line shows once.

### Riverpod and Bloc

Logs from `talker_riverpod_logger` and `talker_bloc_logger` go through the same Talker, so they arrive the same way. Attach the Talker once and pass it to those loggers as usual.

## `package:logger`, `package:logging`, Bloc and Riverpod

If you do not use Talker, use the dedicated read-only adapters:

These packages are new in 1.5.0.

```bash
flutter pub add logspy_logger logspy_logging logspy_bloc logspy_riverpod
```

```dart
// package:logger
final logger = Logger(output: LogSpyLogOutput(inner: ConsoleOutput()));

// package:logging
final link = LogSpyLogging.attach(); // defaults to Logger.root

// package:bloc
Bloc.observer = LogSpyBlocObserver(inner: MyExistingObserver());

// package:riverpod (2.x)
ProviderScope(observers: const [LogSpyProviderObserver()], child: const MyApp());
```

## Custom storage providers & `SharedPreferencesAsync`

By default LOGSPY inspects legacy `SharedPreferences`. To also read `SharedPreferencesAsync`, enable `LogSpyCapture(sharedPreferencesAsync: true)` or register `LogSpyAsyncSharedPreferencesProvider`. For other stores (Hive, Drift, custom caches), implement `LogSpyStorageProvider` and call `LogSpyIntegration.registerStorageProvider(provider)`. Every key and value is passed through LOGSPY's redaction rules automatically.

## Sentry

`LogSpy.run` goes outermost. Sentry goes inside:

```dart
void main() => LogSpy.run(() async {
      await SentryFlutter.init(
        (options) => options.dsn = '...',
        appRunner: () => runApp(const MyApp()),
      );
    });
```

On Android, iOS and desktop both receive every error. `LogSpy.debugLink` is useful as a Sentry tag or in a bug report. It is `null` until the device has connected, so read it when the report is created, not at start-up.

On the web, Flutter has no `PlatformDispatcher.onError`, and Sentry catches uncaught async errors only when it starts in the root zone. With LOGSPY outermost, hand those errors to Sentry with `onError`:

```dart
void main() => LogSpy.run(
      () => SentryFlutter.init((o) => o.dsn = '...', appRunner: () => runApp(const MyApp())),
      onError: (error, stack) => Sentry.captureException(error, stackTrace: stack),
    );
```

`onError` works like the second argument of `runZonedGuarded`, with LOGSPY on or off.

The server's own [reports](reports.md) can run beside Sentry: errors reach both. Reports give a short issue list on your own server, with no performance traces. An app that should send nothing to LOGSPY's list sets `allowReports: false`.


### Using LOGSPY as a drop-in Sentry DSN

Any app using an official Sentry SDK (Flutter, JS, Go, Python, etc.) can send error events straight to your LOGSPY server without changing SDK code. Enable **Store errors** in **Settings → Reports**, copy the DSN shown there, and pass it to your SDK:

```dart
await SentryFlutter.init(
  (options) => options.dsn = 'http://logspy@192.168.1.20:6752/shop',
  appRunner: () => runApp(const MyApp()),
);
```

- Endpoints supported: `POST /api/:project/envelope/` and `POST /api/:project/store/` (plain, `gzip`, or `deflate`).
- When `LOGSPY_INGEST_KEY` or `LOGSPY_INGEST_KEYS` is configured on the server, put that key in the DSN userinfo (validated via `X-Sentry-Auth`, `?sentry_key=`, or HTTP Basic auth).
- Stack traces are reversed into newest-first frames, chained exceptions are preserved, and `release`, `environment`, `level`, `tags`, `user`, and `breadcrumbs` map directly into LOGSPY issues.

## Crashlytics

Crashlytics often replaces `FlutterError.onError` without calling the old handler:

```dart
FlutterError.onError = FirebaseCrashlytics.instance.recordFlutterFatalError;
```

LOGSPY checks its hooks after the first frame and again five seconds later. If a hook is gone, LOGSPY wraps the new handler so both run, and writes a warning to the System tab's message list. Errors thrown before the first frame, after the replacement, are not seen. To avoid that gap, chain the handler yourself:

```dart
final previous = FlutterError.onError;
FlutterError.onError = (details) {
  previous?.call(details);
  FirebaseCrashlytics.instance.recordFlutterFatalError(details);
};
```

Start the reporter before `runApp`, inside `LogSpy.run`.

## Your own `runZonedGuarded`

Use `init` and merge LOGSPY's zone specification. LOGSPY only reads `print` in that zone.

```dart
void main() {
  LogSpy.init();
  runZonedGuarded(
    () => runApp(const MyApp()),
    (error, stack) => myReporter(error, stack),
    zoneSpecification: LogSpy.zoneSpecification,
  );
}
```

`LogSpy.zoneSpecification` is `null` when LOGSPY is off, which is what `runZonedGuarded` expects. If `main` calls `WidgetsFlutterBinding.ensureInitialized()`, call it inside the zone, together with `runApp`, as you would without LOGSPY.

## Routers and builders

| Case | Code |
| ---- | ---- |
| `MaterialApp` | `navigatorObservers: [LogSpy.navigatorObserver]` |
| go_router | `GoRouter(observers: [LogSpy.navigatorObserver], ...)`. Before version 17, also `observers: [LogSpy.createNavigatorObserver()]` in each `ShellRoute` and `StatefulShellBranch` |
| auto_route | `routerConfig: router.config(navigatorObservers: () => [LogSpy.createNavigatorObserver()])` |
| Nested navigators | One observer per navigator: `LogSpy.createNavigatorObserver()` |
| Existing `builder` | `builder: LogSpy.wrapBuilder((context, child) => MyShell(child: child!))` |

`LogSpy.navigatorObserver` is one shared object and a `NavigatorObserver` can serve only one navigator. Use `createNavigatorObserver()` for each extra navigator.

`MaterialApp.router` takes the builder too: `builder: LogSpy.overlay`.

From version 17, go_router tells the observers of the router about its shells too. Observers in the branches do no harm then: LOGSPY records each step once.

Routes are recorded for pages, dialogs and bottom sheets: push, pop, replace and remove. Every console line also carries the page on top. With nested navigators, that is the page of the inner one, such as the open tab's. Going back to a tab that is still loaded opens no page. It is listed as a `replace` with the page that comes on display, and the lines after it carry that page.

A page is listed by the name in its `RouteSettings`. With go_router, that is the name or path of the `GoRoute`, with its parameters filled in, as in `product/240`. A page without a name is listed by the widget of its `Page`, or as `Unnamed page`. Give dialogs and sheets a name with `routeSettings: RouteSettings(name: '/filter')`.

## How LOGSPY stays out of the way

![LOGSPY capture pipeline showing all 6 capture sources, handler chaining, frame-1 and 5-second hook self-healing, deduplication rules, and bounded memory buffers](assets/capture-pipeline.svg)

### Who goes outermost

`LogSpy.run` goes outside `SentryFlutter.init`, outside any `runZonedGuarded`, and outside the app's own start-up. It adds a zone that only watches `print`. Everything else you start inside it behaves as before.

### LOGSPY never calls `ensureInitialized`

`WidgetsFlutterBinding.ensureInitialized()` creates the binding in the current zone. If a library creates it in one zone and `runApp` runs in another, Flutter prints a zone mismatch warning. Sentry on the web is the best-known case.

The zone matters for `print` too. Flutter runs taps, timers from the framework and other events in the zone where the binding was created. If `main` calls `ensureInitialized()` before `LogSpy.run`, those callbacks run outside LOGSPY's zone and their `print()` calls are not captured. Call it inside `LogSpy.run` instead. `debugPrint`, `LogSpy.log` and Talker do not depend on the zone.

LOGSPY never creates the binding. It installs the error and `print` hooks at once, then waits, up to 60 seconds, until your app creates the binding, and only then starts the connection and asks the device for its details. If your app never calls `runApp`, LOGSPY stays idle and writes one warning.

### Every hook chains

| Hook | What LOGSPY does |
| ---- | ---------------- |
| `FlutterError.onError` | Records the error, then calls the earlier handler. |
| `PlatformDispatcher.onError` | Records the error, then returns what the earlier handler returned, or `false` when there was none. App behaviour does not change. |
| `debugPrint` | Wraps it and calls the earlier `debugPrint`. |
| `print` | Zone handler that calls the parent's `print`. |
| `HttpOverrides` (native) | Wraps the earlier override. |

LOGSPY's own failures stay inside LOGSPY. A server that is down, a socket error or a value that cannot be encoded is caught, retried and shown only in the viewer's System tab. It does not reach `FlutterError`, Sentry or Crashlytics.

### Hook re-check

Another package may replace a hook after LOGSPY. After the first frame, and again five seconds later, LOGSPY looks at `FlutterError.onError`, `PlatformDispatcher.onError` and `debugPrint`. If one is no longer LOGSPY's, it wraps the new handler and records a warning in its own messages.

### Deduplication of printed text

One log line can reach LOGSPY by more than one road.

- `debugPrint` output also ends up in `print`, at about 12 KB per second. LOGSPY remembers each `debugPrint` line, as wrapped to `wrapWidth`, and drops one `print` copy of it. It forgets a line when no copies came for 10 seconds, and the oldest lines above 4 million characters. Only whole lines match. With `capture.debugPrint` off the same rule drops the copy, so the text is not recorded at all.
- Flutter prints each error it reports with `debugPrint`. LOGSPY has recorded the error by then, together with the widget or image Flutter names, and leaves this text out. What your own handler prints is recorded.
- Talker prints each entry and also sends it on its stream. LOGSPY drops the printed copy that matches a line it already got from the stream, within 2 seconds.
- Printed text waits one event-loop turn before it is sent, so the stream event can mark it as a duplicate first. What is recorded in the meantime waits behind it, so the order stays that of your app.
- Boxed output (lines drawn with `┌` and `└`, as Talker and `logger` do) is grouped into one entry. A very long or unclosed box is sent in pieces; see [Memory limits](configuration.md#memory-limits).

### One row per request

On Android, iOS and desktop, `HttpOverrides` sees every `dart:io` request, including Dio's default adapter and `package:http`. Dio and `LogSpyHttpClient` register ("claim") each request as `METHOD url` before it is sent. When the `HttpClient` capture sees the same request, it skips it and uses up the claim. A claim from `LogSpyHttpClient` lasts only while the inner client sends, so a client that does not use `dart:io` leaves none behind. A claim from Dio expires after 60 seconds. Adapters that bypass `dart:io` are recorded by the interceptor alone.

An add-on of your own, built on `package:logspy/integration.dart`, can claim too: set `claimIo` on `LogSpyIntegration.startRequest`. When it records another method or URL than the one sent, or cannot set `claimIo`, wrap the send in `LogSpyIntegration.claimDuring` with the method and URL that are sent (LOGSPY 1.5.1 or newer).

A row starts when the app makes the request, before the connection. A server that cannot be reached shows as a pending request until the connection fails.

### Read-only

The Dio interceptor, the `http` wrapper, the Talker link and the MCP server never change what they watch, unless you set `allowNetworkMock: true` (it lets the Dio interceptor and the `http` wrapper answer with mock responses). See [Security](security.md).
