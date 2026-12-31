using System;
using System.Collections.Concurrent;
using System.Net;
using System.Net.WebSockets;
using System.Text;
using System.Text.Json.Nodes;
using System.Threading;
using System.Threading.Tasks;
using LogSpy;
using Xunit;

namespace LogSpy.Tests;

public class TransportTests
{
    [Fact]
    public async Task ConnectsSendsRoomInfoAndReplaysHistoryToTheDebugger()
    {
        var port = FreePort();
        using var listener = new HttpListener();
        listener.Prefixes.Add($"http://127.0.0.1:{port}/");
        listener.Start();

        var frames = new ConcurrentQueue<JsonNode>();
        var createQuery = new TaskCompletionSource<string>();
        var joinQuery = new TaskCompletionSource<string>();
        using var stop = new CancellationTokenSource();

        var serving = Task.Run(async () =>
        {
            while (!stop.IsCancellationRequested)
            {
                var ctx = await listener.GetContextAsync();
                var path = ctx.Request.Url!.AbsolutePath;
                if (path == "/api/v1/room/create")
                {
                    createQuery.TrySetResult(ctx.Request.Url.Query);
                    var json = Encoding.UTF8.GetBytes("{\"data\":{\"address\":\"room1\",\"name\":\"r\"}}");
                    await ctx.Response.OutputStream.WriteAsync(json);
                    ctx.Response.Close();
                }
                else if (path == "/api/v1/ws/room/join")
                {
                    joinQuery.TrySetResult(ctx.Request.Url.Query);
                    var ws = (await ctx.AcceptWebSocketAsync(null)).WebSocket;
                    await Send(ws, "{\"type\":\"connect\",\"content\":{\"selfConnection\":{\"address\":\"c1\",\"userId\":\"Client\"},\"roomConnections\":[]}}");
                    var buf = new byte[64 * 1024];
                    var sentJoin = false;
                    while (ws.State == WebSocketState.Open)
                    {
                        var r = await ws.ReceiveAsync(buf, stop.Token);
                        if (r.MessageType == WebSocketMessageType.Close) break;
                        var node = JsonNode.Parse(Encoding.UTF8.GetString(buf, 0, r.Count))!;
                        frames.Enqueue(node);
                        if (!sentJoin && node["type"]!.GetValue<string>() == "updateRoomInfo")
                        {
                            sentJoin = true;
                            await Send(ws, "{\"type\":\"join\",\"content\":{\"connection\":{\"address\":\"d1\",\"userId\":\"Debugger\"}}}");
                            await Send(ws, "{\"type\":\"message\",\"content\":{\"from\":{\"address\":\"d1\",\"userId\":\"Debugger\"},\"to\":{\"address\":\"c1\"},\"data\":{\"type\":\"debugger-online\",\"data\":{\"latestId\":\"\"}}}}");
                        }
                    }
                }
                else
                {
                    ctx.Response.StatusCode = 404;
                    ctx.Response.Close();
                }
            }
        });

        using var client = new LogSpyClient();
        client.Start(new LogSpyOptions
        {
            Enabled = true,
            Server = $"127.0.0.1:{port}",
            Project = "demo",
            Os = "linux",
            OsVersion = "6.1",
            CaptureUnhandledExceptions = false,
        });
        client.Log("before the debugger password=hunter2");

        var create = await createQuery.Task.WaitAsync(TimeSpan.FromSeconds(10));
        Assert.Contains("name=linux%2F6.1%20logspy-dotnet%2F0.1.0", create);
        Assert.Contains("group=demo", create);
        var join = await joinQuery.Task.WaitAsync(TimeSpan.FromSeconds(10));
        Assert.Contains("address=room1", join);
        Assert.Contains("forceCreate=true", join);

        var deadline = DateTime.UtcNow.AddSeconds(10);
        bool Seen(Func<JsonNode, bool> match)
        {
            foreach (var f in frames) if (match(f)) return true;
            return false;
        }

        while (DateTime.UtcNow < deadline
               && !(Seen(f => f["type"]!.GetValue<string>() == "message" && f["content"]!["data"]!["type"]!.GetValue<string>() == "console")))
            await Task.Delay(50);

        var info = Assert.Single(frames, f => f["type"]!.GetValue<string>() == "updateRoomInfo");
        var tags = info["content"]!["info"]!["tags"]!;
        Assert.Equal("linux/6.1 logspy-dotnet/0.1.0", tags["name"]!.GetValue<string>());
        Assert.Equal("on", tags["tracking"]!.GetValue<string>());

        var clientInfo = Assert.Single(frames, f => f["type"]!.GetValue<string>() == "broadcast"
            && f["content"]!["data"]!["type"]!.GetValue<string>() == "client-info");
        Assert.Equal("logspy-dotnet", clientInfo["content"]!["data"]!["data"]!["sdk"]!.GetValue<string>());
        Assert.False(clientInfo["content"]!["data"]!["data"]!["isDevTools"]!.GetValue<bool>());

        var replay = Assert.Single(frames, f => f["type"]!.GetValue<string>() == "message");
        Assert.Equal("d1", replay["content"]!["to"]!["address"]!.GetValue<string>());
        Assert.Equal("c1", replay["content"]!["from"]!["address"]!.GetValue<string>());
        var text = replay["content"]!["data"]!["data"]!["logs"]![0]!["value"]!.GetValue<string>();
        Assert.Equal("before the debugger password=<redacted>", text);

        client.Stop();
        stop.Cancel();
        listener.Stop();
        try { await serving; } catch { }
    }

    private static Task Send(WebSocket ws, string text) =>
        ws.SendAsync(Encoding.UTF8.GetBytes(text), WebSocketMessageType.Text, true, CancellationToken.None);

    private static int FreePort()
    {
        var l = new System.Net.Sockets.TcpListener(IPAddress.Loopback, 0);
        l.Start();
        var port = ((IPEndPoint)l.LocalEndpoint).Port;
        l.Stop();
        return port;
    }
}
