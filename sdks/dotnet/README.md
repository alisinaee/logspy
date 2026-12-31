# LogSpy for .NET

[LOGSPY](../../README.md) remote logger SDK for .NET (C#). It sends console logs,
unhandled exceptions and `HttpClient` calls to a LOGSPY server, so you can watch a
device or service from the LOGSPY panel. Secrets are hidden on the device, before
anything is buffered or sent.

- NuGet package `LogSpy` 0.1.0, targets `net8.0`.
- Only BCL code (`ClientWebSocket`, `System.Text.Json`) plus
  `Microsoft.Extensions.Logging.Abstractions` for the logger provider.
- SDK id `logspy-dotnet`, room name `{os}/{osVersion} logspy-dotnet/{version}`.
- **Off by default.** With `Enabled = false` (or an empty `Server`) it installs no
  hooks, opens no sockets and allocates no buffers.
- It never throws into your app.

## Install

```sh
dotnet add package LogSpy
```

From source: `dotnet pack src/LogSpy -c Release`, then add the `.nupkg` from
`src/LogSpy/bin/Release` as a local feed.

## Use

```csharp
using LogSpy;

LogSpyClient.Shared.Start(new LogSpyOptions
{
    Enabled = true,                    // false by default
    Server = "192.168.1.20:6752",      // or "https://logspy.example.com/logspy"
    Project = "shop",
    // Secret = "...", Title = "Kitchen tablet", Tracking = LogSpyTracking.OnDemand,
});

LogSpyClient.Shared.Log("hello", LogSpyLevel.Info);
LogSpyClient.Shared.LogParts(LogSpyLevel.Log, "token:", token);   // value is hidden
LogSpyClient.Shared.Route("push", "page", "Checkout", "/checkout");
LogSpyClient.Shared.Identify("user-42", new Dictionary<string, string> { ["plan"] = "pro" });
```

### Microsoft.Extensions.Logging

```csharp
builder.Logging.AddLogSpy();           // ILoggingBuilder extension
// or: new LogSpyLoggerProvider() / factory.AddProvider(new LogSpyLoggerProvider())
```

`Trace`/`Debug` map to `debug`, `Information` to `info`, `Warning` to `warn`,
`Error`/`Critical` to `error`. Exceptions are sent as `error` atoms.

### Unhandled exceptions

`Start` hooks `AppDomain.UnhandledException` and
`TaskScheduler.UnobservedTaskException` when `CaptureUnhandledExceptions` is true
(the default). `Stop` removes the hooks.

### HttpClient

```csharp
var http = new HttpClient(new LogSpyHttpHandler(new HttpClientHandler()));
// With IHttpClientFactory:
services.AddTransient<LogSpyHttpHandler>();
services.AddHttpClient("api").AddHttpMessageHandler<LogSpyHttpHandler>();
```

The handler never changes a request: it does not touch headers, never buffers a
body it does not already hold in memory (`ByteArrayContent`, `StringContent`,
`FormUrlEncodedContent`; other bodies are shown as `(stream)`), and passes the
original request on. Responses are copied while your code reads them, so streaming
still streams. Rows are sent for `readyState` 1, 2 and 4. When LOGSPY is off or
paused the handler just forwards the request.

## Privacy

Redaction runs on the device. By default it hides:

- headers: `authorization`, `cookie`, `set-cookie`, `x-api-key`, `x-logspy-key`, ...
- body keys and query parameters: `password`, `token`, `access_token`, `api_key`, ...
- by shape, in any text: JWTs, `Bearer`/`Basic` credentials, `name=value` of secret
  names, the password in `scheme://user:pass@host`, and card numbers (Luhn).

Tune it with `RedactHeaders`, `RedactBodyKeys`, `RedactQueryParams`,
`RedactPatterns` (`Phone` and `IranNationalId` are off by default) and
`MaxBodyBytes` (default 2 MB). The privacy rules set on the server are added on start.

## Connection

The room is created with `POST /api/v1/room/create`, then the client joins the
WebSocket. If the connection drops it retries after 2 s, multiplying by 1.5 up to
30 s, and the delay resets on `connect`. It pings after 5 s of silence and
reconnects after 10 s without any frame. The last 5,000 messages (about 24 MB) are
kept and replayed when the panel sends `debugger-online`.

Supported panel commands: `/help`, `/status`, `/tracking on|off`, `/actions`.

## Develop

```sh
dotnet test        # xUnit; includes the shared redaction vectors
```

The tests read `packages/logspy/test/format/vectors.json` and `vectors_parts.json`
from the repository.

## License

MIT, see [LICENSE](LICENSE).
