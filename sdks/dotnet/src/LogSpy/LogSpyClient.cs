using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Net.Http;
using System.Net.WebSockets;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.Encodings.Web;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Threading;
using System.Threading.Channels;
using System.Threading.Tasks;

namespace LogSpy;

/// <summary>
/// The LOGSPY client. Use <see cref="Shared"/>. Nothing runs (no hooks, sockets or
/// buffers) until <see cref="Start"/> gets options with <c>Enabled = true</c>.
/// No member throws into the host app.
/// </summary>
public sealed class LogSpyClient : IDisposable
{
    private const int InitialRetryMs = 2000;
    private const int MaxRetryMs = 30000;
    private const double RetryFactor = 1.5;
    private const int HeartbeatMs = 5000;

    private static readonly JsonSerializerOptions JsonOut = new() { Encoder = JavaScriptEncoder.UnsafeRelaxedJsonEscaping };

    /// <summary>The client used by the logger provider, the HTTP handler and the exception hooks unless told otherwise.</summary>
    public static LogSpyClient Shared { get; } = new();

    private readonly object _gate = new();
    private readonly SemaphoreSlim _lifecycle = new(1, 1);
    private LogSpyOptions? _options;
    private LogSpyScrubber? _scrubber;
    private LogSpyRingBuffer? _history;
    private string _deviceName = "";
    private string _clientId = LogSpyProtocol.RandomId();
    private string? _room;
    private JsonNode? _self;
    private JsonNode? _debugger;
    private Channel<string>? _outbound;
    private CancellationTokenSource? _cts;
    private bool _paused;
    private string? _user;
    private Dictionary<string, string> _traits = new();
    private int _retryMs = InitialRetryMs;
    private bool _hooked;
    private UnhandledExceptionEventHandler? _unhandled;
    private EventHandler<UnobservedTaskExceptionEventArgs>? _unobserved;

    public bool IsEnabled
    {
        get { lock (_gate) return _options is not null; }
    }

    /// <summary>True while data is recorded: started and not paused.</summary>
    public bool IsActive
    {
        get { lock (_gate) return _options is not null && !_paused; }
    }

    public string DeviceName
    {
        get { lock (_gate) return _deviceName; }
    }

    public int HistoryCount
    {
        get { lock (_gate) return _history?.Count ?? 0; }
    }

    /// <summary>Starts LOGSPY. Does nothing unless <c>Enabled</c> is true and <c>Server</c> is set.</summary>
    public void Start(LogSpyOptions options)
    {
        try
        {
            Stop();
            if (options is null || !options.IsActive) return;
            var o = options.Clone();
            var (os, osVersion) = LogSpyProtocol.CurrentPlatform();
            CancellationTokenSource cts;
            lock (_gate)
            {
                _options = o;
                _scrubber = new LogSpyScrubber(o);
                _history = new LogSpyRingBuffer();
                _deviceName = LogSpyProtocol.DeviceName(o.Os ?? os, o.OsVersion ?? osVersion);
                _clientId = LogSpyProtocol.RandomId();
                _room = null;
                _paused = o.Tracking == LogSpyTracking.OnDemand;
                _retryMs = InitialRetryMs;
                cts = _cts = new CancellationTokenSource();
            }

            if (o.CaptureUnhandledExceptions) InstallHooks();
            _ = Task.Run(() => RunAsync(cts.Token));
        }
        catch
        {
            // Never throw into the host app.
        }
    }

    /// <summary>Stops LOGSPY, removes the hooks and drops the buffers.</summary>
    public void Stop()
    {
        try
        {
            RemoveHooks();
            CancellationTokenSource? cts;
            lock (_gate)
            {
                cts = _cts;
                _cts = null;
                _options = null;
                _scrubber = null;
                _history = null;
                _self = null;
                _debugger = null;
                _outbound = null;
                _room = null;
            }

            cts?.Cancel();
            cts?.Dispose();
        }
        catch
        {
            // Never throw into the host app.
        }
    }

    public void Dispose() => Stop();

    public void Pause()
    {
        lock (_gate) _paused = true;
        SendRoomInfo();
    }

    public void Resume()
    {
        lock (_gate) _paused = false;
        SendRoomInfo();
    }

    /// <summary>Labels this device with a user and optional string traits.</summary>
    public void Identify(string user, IDictionary<string, string>? traits = null)
    {
        lock (_gate)
        {
            _user = user;
            _traits = traits is null ? new() : new Dictionary<string, string>(traits);
        }

        SendRoomInfo();
    }

    // ---------------------------------------------------------------- capture

    /// <summary>Records one line. <paramref name="tag"/> is written as <c>[tag] </c> before the message.</summary>
    public void Log(string message, LogSpyLevel level = LogSpyLevel.Log, string? tag = null, string route = "")
    {
        try
        {
            var scrubber = ActiveScrubber();
            if (scrubber is null) return;
            var text = scrubber.Text(tag is null ? message : $"[{tag}] {message}");
            Console(level, new List<JsonNode> { StringAtom(text) }, scrubber.Text(route));
        }
        catch
        {
            // Never throw into the host app.
        }
    }

    /// <summary>Records the parts of one call, like <c>console.log('token:', token)</c>: a value after a secret name is hidden.</summary>
    public void LogParts(LogSpyLevel level, params object?[] parts)
    {
        try
        {
            var scrubber = ActiveScrubber();
            if (scrubber is null) return;
            var atoms = scrubber.Parts(parts).Select(p => ToAtom(p, scrubber)).ToList();
            Console(level, atoms, "");
        }
        catch
        {
            // Never throw into the host app.
        }
    }

    /// <summary>Records an exception as an <c>error</c> atom.</summary>
    public void LogException(Exception exception, string? message = null, LogSpyLevel level = LogSpyLevel.Error, string route = "")
    {
        try
        {
            var scrubber = ActiveScrubber();
            if (scrubber is null) return;
            var atoms = new List<JsonNode>();
            if (!string.IsNullOrEmpty(message)) atoms.Add(StringAtom(scrubber.Text(message)));
            atoms.Add(ErrorAtom(exception, scrubber));
            Console(level, atoms, scrubber.Text(route));
        }
        catch
        {
            // Never throw into the host app.
        }
    }

    /// <summary>Records a route change. Each part is hidden on its own.</summary>
    public void Route(string operation, string kind, string name, string address)
    {
        try
        {
            var scrubber = ActiveScrubber();
            if (scrubber is null) return;
            var safeAddress = scrubber.Text(address);
            var marker = LogSpyProtocol.RouteMarker(operation, kind, scrubber.Text(name), safeAddress);
            Console(LogSpyLevel.Debug, new List<JsonNode> { StringAtom(marker) }, safeAddress);
        }
        catch
        {
            // Never throw into the host app.
        }
    }

    internal LogSpyScrubber? ActiveScrubber()
    {
        lock (_gate) return _options is not null && !_paused ? _scrubber : null;
    }

    internal int MaxBodyBytes
    {
        get { lock (_gate) return Math.Max(0, _options?.MaxBodyBytes ?? 0); }
    }

    private static JsonNode StringAtom(string text) => new JsonObject
    {
        ["id"] = LogSpyProtocol.RandomId(),
        ["type"] = "string",
        ["value"] = text,
    };

    private static JsonNode ErrorAtom(Exception e, LogSpyScrubber scrubber) => new JsonObject
    {
        ["id"] = LogSpyProtocol.RandomId(),
        ["type"] = "error",
        ["value"] = scrubber.Text(e.ToString()),
    };

    private static JsonNode ToAtom(object? value, LogSpyScrubber scrubber) => value switch
    {
        null => new JsonObject { ["id"] = LogSpyProtocol.RandomId(), ["type"] = "null", ["value"] = null },
        bool b => new JsonObject { ["id"] = LogSpyProtocol.RandomId(), ["type"] = "boolean", ["value"] = b },
        int or long or short or byte or sbyte or uint or ushort or ulong => new JsonObject
        {
            ["id"] = LogSpyProtocol.RandomId(),
            ["type"] = "number",
            ["value"] = JsonValue.Create(Convert.ToDecimal(value, System.Globalization.CultureInfo.InvariantCulture)),
        },
        double or float or decimal => NumberAtom(Convert.ToDouble(value, System.Globalization.CultureInfo.InvariantCulture)),
        System.Numerics.BigInteger big => new JsonObject { ["id"] = LogSpyProtocol.RandomId(), ["type"] = "bigint", ["value"] = big + "n" },
        Exception e => ErrorAtom(e, scrubber),
        string s => StringAtom(scrubber.Text(s)),
        _ => StringAtom(scrubber.Text(Convert.ToString(value, System.Globalization.CultureInfo.InvariantCulture))),
    };

    private static JsonNode NumberAtom(double d) => new JsonObject
    {
        ["id"] = LogSpyProtocol.RandomId(),
        ["type"] = "number",
        // NaN and infinity are sent as strings.
        ["value"] = double.IsFinite(d) ? JsonValue.Create(d) : JsonValue.Create(d.ToString(System.Globalization.CultureInfo.InvariantCulture)),
    };

    private void Console(LogSpyLevel level, List<JsonNode> atoms, string route)
    {
        var id = LogSpyProtocol.RandomId();
        var logs = new JsonArray();
        foreach (var atom in atoms) logs.Add(atom);
        var message = new JsonObject
        {
            ["role"] = "client",
            ["type"] = "console",
            ["data"] = new JsonObject
            {
                ["id"] = id,
                ["logType"] = level.ToString().ToLowerInvariant(),
                ["logs"] = logs,
                ["time"] = LogSpyProtocol.NowMs(),
                ["url"] = route,
            },
        };
        Broadcast(id, message.ToJsonString(JsonOut));
    }

    /// <summary>Stores a network row (already scrubbed) and sends it.</summary>
    internal void BroadcastNetwork(JsonObject item)
    {
        try
        {
            var id = item["id"]?.GetValue<string>() ?? LogSpyProtocol.RandomId();
            var message = new JsonObject { ["role"] = "client", ["type"] = "network", ["data"] = item };
            Broadcast(id, message.ToJsonString(JsonOut));
        }
        catch
        {
            // Never throw into the host app.
        }
    }

    private void Broadcast(string id, string messageJson)
    {
        Channel<string>? outbound;
        lock (_gate)
        {
            if (_options is null || _history is null) return;
            _history.Append(id, messageJson);
            outbound = _outbound;
        }

        outbound?.Writer.TryWrite("{\"type\":\"broadcast\",\"content\":{\"data\":" + messageJson + "}}");
    }

    // ------------------------------------------------------- unhandled errors

    private void InstallHooks()
    {
        lock (_gate)
        {
            if (_hooked) return;
            _hooked = true;
            _unhandled = (_, e) =>
            {
                if (e.ExceptionObject is Exception ex)
                    LogException(ex, e.IsTerminating ? "Unhandled exception (terminating)" : "Unhandled exception");
            };
            _unobserved = (_, e) => LogException(e.Exception, "Unobserved task exception");
            AppDomain.CurrentDomain.UnhandledException += _unhandled;
            TaskScheduler.UnobservedTaskException += _unobserved;
        }
    }

    private void RemoveHooks()
    {
        lock (_gate)
        {
            if (!_hooked) return;
            _hooked = false;
            if (_unhandled is not null) AppDomain.CurrentDomain.UnhandledException -= _unhandled;
            if (_unobserved is not null) TaskScheduler.UnobservedTaskException -= _unobserved;
            _unhandled = null;
            _unobserved = null;
        }
    }

    // -------------------------------------------------------------- transport

    private async Task RunAsync(CancellationToken ct)
    {
        using var http = new HttpClient { Timeout = TimeSpan.FromSeconds(10) };
        try
        {
            await RefreshSettingsAsync(http, ct).ConfigureAwait(false);
        }
        catch
        {
            // Settings are optional.
        }

        while (!ct.IsCancellationRequested)
        {
            var forgetRoom = false;
            try
            {
                LogSpyOptions options;
                string name;
                string? room;
                string clientId;
                lock (_gate)
                {
                    if (_options is null) return;
                    options = _options;
                    name = _deviceName;
                    room = _room;
                    clientId = _clientId;
                }

                if (room is null)
                {
                    room = await CreateRoomAsync(http, options, name, ct).ConfigureAwait(false);
                    if (room is not null) lock (_gate) _room = room;
                }

                if (room is not null)
                {
                    using var ws = new ClientWebSocket();
                    await ws.ConnectAsync(new Uri(LogSpyProtocol.RoomJoinUrl(options, room, clientId)), ct).ConfigureAwait(false);
                    // A socket that ends before `connect` loses its room.
                    forgetRoom = !await SessionAsync(ws, ct).ConfigureAwait(false);
                }
            }
            catch (OperationCanceledException) when (ct.IsCancellationRequested)
            {
                return;
            }
            catch
            {
                // Offline: retry below.
            }

            int wait;
            lock (_gate)
            {
                if (forgetRoom) _room = null;
                wait = _retryMs;
                _retryMs = (int)Math.Min(_retryMs * RetryFactor, MaxRetryMs);
            }

            try
            {
                await Task.Delay(wait, ct).ConfigureAwait(false);
            }
            catch (OperationCanceledException)
            {
                return;
            }
        }
    }

    private static async Task<string?> CreateRoomAsync(HttpClient http, LogSpyOptions options, string name, CancellationToken ct)
    {
        var secret = options.Secret ?? "";
        var body = new JsonObject { ["useSecret"] = secret.Length > 0, ["secret"] = secret }.ToJsonString();
        using var content = new StringContent(body, Encoding.UTF8, "application/json");
        using var response = await http.PostAsync(LogSpyProtocol.RoomCreateUrl(options, name), content, ct).ConfigureAwait(false);
        var text = await response.Content.ReadAsStringAsync(ct).ConfigureAwait(false);
        var address = JsonNode.Parse(text)?["data"]?["address"]?.GetValue<string>();
        return string.IsNullOrEmpty(address) ? null : address;
    }

    // Privacy rules of the server are added to the local ones.
    private async Task RefreshSettingsAsync(HttpClient http, CancellationToken ct)
    {
        LogSpyOptions options;
        lock (_gate)
        {
            if (_options is null) return;
            options = _options;
        }

        using var request = new HttpRequestMessage(HttpMethod.Get, LogSpyProtocol.SettingsUrl(options));
        if (!string.IsNullOrEmpty(options.IngestKey)) request.Headers.TryAddWithoutValidation("X-LogSpy-Key", options.IngestKey);
        using var response = await http.SendAsync(request, ct).ConfigureAwait(false);
        if (!response.IsSuccessStatusCode) return;
        var privacy = JsonNode.Parse(await response.Content.ReadAsStringAsync(ct).ConfigureAwait(false))?["data"]?["settings"]?["privacy"];
        var headers = (privacy?["headers"] as JsonArray)?.Select(n => n?.GetValue<string>()).OfType<string>().ToList() ?? new();
        var keys = (privacy?["keys"] as JsonArray)?.Select(n => n?.GetValue<string>()).OfType<string>().ToList() ?? new();
        if (headers.Count == 0 && keys.Count == 0) return;
        lock (_gate)
        {
            if (_options is null) return;
            foreach (var h in headers) _options.RedactHeaders.Add(h);
            foreach (var k in keys)
            {
                _options.RedactBodyKeys.Add(k);
                _options.RedactQueryParams.Add(k);
            }

            _scrubber = new LogSpyScrubber(_options);
        }
    }

    // Returns true when `connect` arrived.
    private async Task<bool> SessionAsync(ClientWebSocket ws, CancellationToken ct)
    {
        var channel = Channel.CreateUnbounded<string>(new UnboundedChannelOptions { SingleReader = true });
        using var session = CancellationTokenSource.CreateLinkedTokenSource(ct);
        var gotConnect = false;
        lock (_gate)
        {
            if (_options is null) return true;
            _outbound = channel;
        }

        var sender = Task.Run(async () =>
        {
            try
            {
                await foreach (var frame in channel.Reader.ReadAllAsync(session.Token).ConfigureAwait(false))
                    await ws.SendAsync(Encoding.UTF8.GetBytes(frame), WebSocketMessageType.Text, true, session.Token).ConfigureAwait(false);
            }
            catch
            {
                // The receive loop ends the session.
            }
        });

        try
        {
            var buffer = new byte[16 * 1024];
            using var message = new MemoryStream();
            Task<WebSocketReceiveResult>? pending = null;
            var pinged = false;
            while (ws.State == WebSocketState.Open && !ct.IsCancellationRequested)
            {
                pending ??= ws.ReceiveAsync(buffer, session.Token);
                using var tick = CancellationTokenSource.CreateLinkedTokenSource(session.Token);
                var timer = Task.Delay(HeartbeatMs, tick.Token);
                var done = await Task.WhenAny(pending, timer).ConfigureAwait(false);
                if (done == pending)
                {
                    tick.Cancel();
                    var result = await pending.ConfigureAwait(false);
                    pending = null;
                    pinged = false;
                    if (result.MessageType == WebSocketMessageType.Close) break;
                    if (result.MessageType == WebSocketMessageType.Text)
                    {
                        if (message.Length < 8 * 1024 * 1024) message.Write(buffer, 0, result.Count);
                        if (result.EndOfMessage)
                        {
                            if (HandleFrame(Encoding.UTF8.GetString(message.GetBuffer(), 0, (int)message.Length), channel.Writer)) gotConnect = true;
                            message.SetLength(0);
                        }
                    }
                    else if (result.EndOfMessage)
                    {
                        message.SetLength(0);
                    }
                }
                else
                {
                    // 5 s of silence: ping. 10 s: reconnect.
                    if (pinged) break;
                    channel.Writer.TryWrite("{\"type\":\"ping\",\"content\":null}");
                    pinged = true;
                }
            }
        }
        finally
        {
            lock (_gate)
            {
                if (ReferenceEquals(_outbound, channel)) _outbound = null;
                _debugger = null;
            }

            channel.Writer.TryComplete();
            session.Cancel();
            try
            {
                await sender.ConfigureAwait(false);
            }
            catch
            {
                // Ignore.
            }
        }

        return gotConnect;
    }

    // Returns true for `connect`.
    private bool HandleFrame(string raw, ChannelWriter<string> writer)
    {
        JsonNode? frame;
        try
        {
            frame = JsonNode.Parse(raw);
        }
        catch
        {
            return false;
        }

        var type = (frame?["type"] as JsonValue)?.TryGetValue<string>(out var t) == true ? t : null;
        if (type is null) return false;
        var content = frame!["content"];
        try
        {
            switch (type)
            {
                case "connect":
                {
                    JsonNode? debugger = null;
                    if (content?["roomConnections"] is JsonArray conns)
                        debugger = conns.FirstOrDefault(c => c?["userId"]?.GetValue<string>() == "Debugger");
                    lock (_gate)
                    {
                        _self = content?["selfConnection"]?.DeepClone();
                        _debugger = debugger?.DeepClone();
                        _retryMs = InitialRetryMs;
                    }

                    SendRoomInfo();
                    if (debugger is not null) SendClientInfo();
                    return true;
                }
                case "join":
                    if (content?["connection"] is JsonNode joined && joined["userId"]?.GetValue<string>() == "Debugger")
                    {
                        lock (_gate) _debugger = joined.DeepClone();
                        SendClientInfo();
                    }

                    break;
                case "leave":
                    if (content?["connection"]?["userId"]?.GetValue<string>() == "Debugger") lock (_gate) _debugger = null;
                    break;
                case "message":
                    HandleMessage(content);
                    break;
                case "close":
                case "error":
                    writer.TryComplete();
                    break;
            }
        }
        catch
        {
            // Never throw into the host app.
        }

        return false;
    }

    private void HandleMessage(JsonNode? content)
    {
        var to = content?["to"]?["address"]?.GetValue<string>();
        var from = content?["from"];
        var data = content?["data"];
        var type = data?["type"]?.GetValue<string>();
        if (from is null || type is null) return;
        string? mine;
        lock (_gate) mine = _self?["address"]?.GetValue<string>();
        if (mine is not null && to is not null && to != mine) return;

        switch (type)
        {
            case "debugger-online":
            {
                var latest = data?["data"]?["latestId"] as JsonValue;
                string? latestId = null;
                latest?.TryGetValue(out latestId);
                FlushHistory(from, latestId);
                break;
            }
            case "refresh":
                if ((data?["data"] as JsonValue)?.TryGetValue<string>(out var target) == true && target == "system")
                    SendTo(from, SystemMessage());
                break;
            case "debug":
                if ((data?["data"] as JsonValue)?.TryGetValue<string>(out var text) == true) HandleCommand(from, text.Trim());
                break;
        }
    }

    private void FlushHistory(JsonNode to, string? latestId)
    {
        List<string> items;
        string self;
        Channel<string>? outbound;
        lock (_gate)
        {
            if (_self is null || _history is null) return;
            items = _history.Since(latestId);
            self = _self.ToJsonString();
            outbound = _outbound;
        }

        var target = to.ToJsonString();
        foreach (var json in items)
            outbound?.Writer.TryWrite("{\"type\":\"message\",\"content\":{\"data\":" + json + ",\"from\":" + self + ",\"to\":" + target + "}}");
    }

    private void SendTo(JsonNode to, JsonObject message)
    {
        Channel<string>? outbound;
        string self;
        lock (_gate)
        {
            if (_self is null) return;
            outbound = _outbound;
            self = _self.ToJsonString();
        }

        outbound?.Writer.TryWrite("{\"type\":\"message\",\"content\":{\"data\":" + message.ToJsonString(JsonOut) + ",\"from\":" + self + ",\"to\":" + to.ToJsonString() + "}}");
    }

    private void Reply(JsonNode to, string level, string text) => SendTo(to, new JsonObject
    {
        ["role"] = "client",
        ["type"] = "console",
        ["data"] = new JsonObject
        {
            ["id"] = LogSpyProtocol.RandomId(),
            ["logType"] = level,
            ["logs"] = new JsonArray(StringAtom(text)),
            ["time"] = LogSpyProtocol.NowMs(),
            ["url"] = "",
        },
    });

    // `/` commands from the panel. console.clear() and other text is ignored.
    private void HandleCommand(JsonNode from, string text)
    {
        if (!text.StartsWith('/')) return;
        var args = text.Split(' ', StringSplitOptions.RemoveEmptyEntries);
        bool remote;
        bool paused;
        lock (_gate)
        {
            remote = _options?.RemoteControl ?? false;
            paused = _paused;
        }

        switch (args[0])
        {
            case "/help":
                Reply(from, "info", remote
                    ? "Commands: /help, /status, /tracking on|off, /actions"
                    : "Commands: /help, /status");
                break;
            case "/status":
                Reply(from, "info", $"tracking: {(paused ? "off" : "on")}; user: {_user ?? "-"}");
                break;
            case "/tracking" when remote && args.Length == 2 && (args[1] == "on" || args[1] == "off"):
                if (args[1] == "on") Resume();
                else Pause();
                Reply(from, "info", $"tracking {args[1]}");
                break;
            case "/actions" when remote:
                Reply(from, "info", "No actions.");
                break;
            default:
                Reply(from, "error", $"Unknown or unsupported command: {args[0]}");
                break;
        }
    }

    private JsonObject SystemMessage()
    {
        string name;
        lock (_gate) name = _deviceName;
        var (os, _) = LogSpyProtocol.CurrentPlatform();
        return new JsonObject
        {
            ["role"] = "client",
            ["type"] = "system",
            ["data"] = new JsonObject
            {
                ["id"] = LogSpyProtocol.RandomId(),
                ["system"] = new JsonObject
                {
                    ["ua"] = name,
                    ["platform"] = os,
                    ["details"] = new JsonObject
                    {
                        ["runtime"] = RuntimeInformation.FrameworkDescription,
                        ["os"] = RuntimeInformation.OSDescription,
                        ["architecture"] = RuntimeInformation.ProcessArchitecture.ToString(),
                        ["processors"] = Environment.ProcessorCount,
                    },
                },
                ["features"] = new JsonObject(),
            },
        };
    }

    private void SendClientInfo()
    {
        string name;
        Channel<string>? outbound;
        lock (_gate)
        {
            name = _deviceName;
            outbound = _outbound;
        }

        var info = new JsonObject
        {
            ["role"] = "client",
            ["type"] = "client-info",
            ["data"] = new JsonObject
            {
                ["sdk"] = LogSpyVersion.SdkId,
                ["isDevTools"] = false,
                ["ua"] = name,
                ["plugins"] = new JsonArray("ConsolePlugin", "NetworkPlugin", "SystemPlugin"),
            },
        };
        // Sent to everyone, not kept in the history.
        outbound?.Writer.TryWrite("{\"type\":\"broadcast\",\"content\":{\"data\":" + info.ToJsonString(JsonOut) + "}}");
    }

    internal JsonObject? BuildRoomInfo()
    {
        lock (_gate)
        {
            if (_options is null || _scrubber is null) return null;
            var tags = new JsonObject
            {
                ["title"] = _options.Title ?? _deviceName,
                ["name"] = _deviceName,
                ["group"] = _options.Project,
            };
            if (_options.RemoteControl) tags["tracking"] = _paused ? "off" : "on";
            if (!string.IsNullOrEmpty(_user)) tags["user"] = _scrubber.Text(_user);
            if (_traits.Count > 0) tags["traits"] = JsonSerializer.Serialize(_scrubber.Fields(_traits), JsonOut);
            return new JsonObject
            {
                ["type"] = "updateRoomInfo",
                ["content"] = new JsonObject
                {
                    ["info"] = new JsonObject
                    {
                        ["name"] = _deviceName,
                        ["group"] = _options.Project,
                        ["tags"] = tags,
                    },
                },
            };
        }
    }

    private void SendRoomInfo()
    {
        try
        {
            var frame = BuildRoomInfo();
            Channel<string>? outbound;
            lock (_gate) outbound = _outbound;
            if (frame is not null) outbound?.Writer.TryWrite(frame.ToJsonString(JsonOut));
        }
        catch
        {
            // Never throw into the host app.
        }
    }
}
