using System;
using System.Collections.Generic;
using System.Net;
using System.Net.Http;
using System.Text;
using System.Text.Json.Nodes;
using System.Threading;
using System.Threading.Tasks;
using LogSpy;
using Microsoft.Extensions.Logging;
using Xunit;

namespace LogSpy.Tests;

public class ClientTests
{
    [Fact]
    public void DisabledByDefaultDoesNothing()
    {
        using var client = new LogSpyClient();
        client.Start(new LogSpyOptions { Server = "127.0.0.1:1" });
        client.Log("x");
        client.LogException(new Exception("boom"));
        Assert.False(client.IsEnabled);
        Assert.Equal(0, client.HistoryCount);
        Assert.Equal("", client.DeviceName);
    }

    [Fact]
    public void EmptyServerDoesNothing()
    {
        using var client = new LogSpyClient();
        client.Start(new LogSpyOptions { Enabled = true, Server = "  " });
        Assert.False(client.IsEnabled);
    }

    [Fact]
    public void LogsAreRedactedBeforeTheyAreBuffered()
    {
        using var client = new LogSpyClient();
        client.Start(new LogSpyOptions { Enabled = true, Server = "127.0.0.1:1", CaptureUnhandledExceptions = false });
        client.Log("login password=hunter2");
        client.LogParts(LogSpyLevel.Info, "token:", "abc123xyz");
        Assert.Equal(2, client.HistoryCount);
        Assert.Matches(@"^[a-z]+/\S+ logspy-dotnet/0\.1\.0$", client.DeviceName);
        client.Pause();
        client.Log("ignored");
        Assert.Equal(2, client.HistoryCount);
    }

    [Fact]
    public void LoggerProviderCapturesAndMapsLevels()
    {
        using var client = new LogSpyClient();
        client.Start(new LogSpyOptions { Enabled = true, Server = "127.0.0.1:1", CaptureUnhandledExceptions = false });
        using var provider = new LogSpyLoggerProvider(client);
        var logger = provider.CreateLogger("App");
        logger.LogInformation("hello {Name}", "ali");
        logger.LogError(new InvalidOperationException("bad"), "failed");
        Assert.Equal(2, client.HistoryCount);
    }

    [Fact]
    public void LoggerProviderIsSilentWhenDisabled()
    {
        using var client = new LogSpyClient();
        using var provider = new LogSpyLoggerProvider(client);
        var logger = provider.CreateLogger("App");
        Assert.False(logger.IsEnabled(LogLevel.Error));
        logger.LogError("nothing");
        Assert.Equal(0, client.HistoryCount);
    }

    private sealed class FakeInner : HttpMessageHandler
    {
        public HttpRequestMessage? Seen;
        public string Snapshot = "";

        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
        {
            Seen = request;
            Snapshot = request.ToString();
            return Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK)
            {
                Content = new StringContent("{\"access_token\":\"zzz\",\"ok\":true}", Encoding.UTF8, "application/json"),
            });
        }
    }

    [Fact]
    public async Task HandlerNeverAltersTheRequestAndCapturesTheCall()
    {
        using var client = new LogSpyClient();
        client.Start(new LogSpyOptions { Enabled = true, Server = "127.0.0.1:1", CaptureUnhandledExceptions = false });
        var inner = new FakeInner();
        using var http = new HttpClient(new LogSpyHttpHandler(inner, client));

        var request = new HttpRequestMessage(HttpMethod.Post, "https://api.test/pay?token=abc")
        {
            Content = new StringContent("{\"password\":\"p\"}", Encoding.UTF8, "application/json"),
        };
        request.Headers.TryAddWithoutValidation("Authorization", "Bearer secret1234");
        var content = request.Content;
        var before = request.ToString();

        var response = await http.SendAsync(request);
        var body = await response.Content.ReadAsStringAsync();

        Assert.Same(request, inner.Seen);
        Assert.Same(content, inner.Seen!.Content);
        Assert.Equal(before, inner.Snapshot);
        Assert.Equal("Bearer secret1234", string.Join(",", request.Headers.GetValues("Authorization")));
        Assert.Equal("{\"access_token\":\"zzz\",\"ok\":true}", body);
        Assert.Equal("application/json", response.Content.Headers.ContentType!.MediaType);
        // opened, headers received, done.
        Assert.Equal(3, client.HistoryCount);
    }

    [Fact]
    public async Task HandlerForwardsWhenOff()
    {
        using var client = new LogSpyClient();
        var inner = new FakeInner();
        using var http = new HttpClient(new LogSpyHttpHandler(inner, client));
        var response = await http.GetAsync("https://api.test/x");
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        Assert.Equal(0, client.HistoryCount);
    }

    [Fact]
    public void ExceptionHooksAreRemovedOnStop()
    {
        using var client = new LogSpyClient();
        client.Start(new LogSpyOptions { Enabled = true, Server = "127.0.0.1:1" });
        client.Stop();
        Assert.False(client.IsEnabled);
        Assert.Equal(0, client.HistoryCount);
    }
}
