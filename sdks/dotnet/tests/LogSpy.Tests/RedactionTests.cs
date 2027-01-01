using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text.Json;
using LogSpy;
using Xunit;

namespace LogSpy.Tests;

public class RedactionTests
{
    private static JsonElement Load(string file)
    {
        var path = Path.Combine(AppContext.BaseDirectory, "vectors", file);
        Assert.True(File.Exists(path), $"Missing shared vectors: {path}");
        return JsonDocument.Parse(File.ReadAllText(path)).RootElement;
    }

    private static LogSpyScrubber Scrubber() => new(new LogSpyOptions());

    [Fact]
    public void SharedTextVectors()
    {
        var cases = Load("vectors.json").EnumerateArray().ToList();
        Assert.True(cases.Count > 20);
        var names = new HashSet<string>(LogSpyRedactor.DefaultKeys.Concat(LogSpyRedactor.DefaultHeaders).Select(LogSpyRedactor.NormalizeKey));
        foreach (var item in cases)
        {
            var input = item.GetProperty("in").GetString()!;
            var expected = item.GetProperty("out").GetString()!;
            var patterns = new HashSet<LogSpyPattern>(LogSpyRedactor.DefaultPatterns);
            if (item.TryGetProperty("enable", out var enable))
                foreach (var id in enable.EnumerateArray())
                {
                    Assert.True(LogSpyPatterns.TryParse(id.GetString()!, out var p));
                    patterns.Add(p);
                }

            var output = SecretPatterns.Apply(input, patterns, names);
            Assert.Equal(expected, output);
            // Hiding twice changes nothing.
            Assert.Equal(expected, SecretPatterns.Apply(output, patterns, names));
        }
    }

    private static object? FromJson(JsonElement e) => e.ValueKind switch
    {
        JsonValueKind.String => e.GetString(),
        JsonValueKind.Number => e.TryGetInt64(out var l) ? l : e.GetDouble(),
        JsonValueKind.True => true,
        JsonValueKind.False => false,
        JsonValueKind.Null => null,
        _ => e.GetRawText(),
    };

    [Fact]
    public void SharedPartsVectors()
    {
        var cases = Load("vectors_parts.json").EnumerateArray().ToList();
        Assert.True(cases.Count >= 10);
        var scrubber = Scrubber();
        foreach (var item in cases)
        {
            var input = item.GetProperty("in").EnumerateArray().Select(FromJson).ToList();
            var expected = item.GetProperty("out").EnumerateArray().Select(FromJson).ToList();
            // A log call hides what follows a secret name, then each text on its own
            // (console format strings are a browser thing: only the parts step runs).
            var web = item.TryGetProperty("web", out var w) && w.GetBoolean();
            var output = scrubber.Parts(input).Select(p => p is string t && !web ? scrubber.Text(t) : p).ToList();
            Assert.Equal(expected.Count, output.Count);
            for (var i = 0; i < expected.Count; i++)
                Assert.True(Equals(expected[i], output[i]), $"{item.GetProperty("in").GetRawText()} part {i}: {output[i]}");
        }
    }

    [Fact]
    public void HeadersAreHiddenByName()
    {
        var headers = new[]
        {
            new KeyValuePair<string, string>("Authorization", "Bearer x1y2z3w4"),
            new KeyValuePair<string, string>("X-LogSpy-Key", "k"),
            new KeyValuePair<string, string>("Accept", "text/plain"),
        };
        var o = Scrubber().Headers(headers);
        Assert.Equal("<redacted>", o[0].Value);
        Assert.Equal("<redacted>", o[1].Value);
        Assert.Equal("text/plain", o[2].Value);
    }

    [Theory]
    [InlineData("/login?token=hunter2&page=2", "/login?token=%3Credacted%3E&page=2")]
    [InlineData("https://a.test/x?accessToken=s1&page=2#idToken=s2", "https://a.test/x?accessToken=%3Credacted%3E&page=2#idToken=%3Credacted%3E")]
    [InlineData("https://bob:p@hunter2@a.test/x", "https://bob:%3Credacted%3E@a.test/x")]
    [InlineData("https://a.test/p?q=a%20b&page=2", "https://a.test/p?q=a%20b&page=2")]
    public void UrlsAreRedacted(string input, string expected) =>
        Assert.Equal(expected, LogSpyRedactor.RedactUrl(input));

    [Fact]
    public void JsonAndFormBodiesAreRedacted()
    {
        var s = Scrubber();
        Assert.Equal("{\"user\":\"a\",\"password\":\"<redacted>\",\"n\":{\"api_key\":\"<redacted>\"}}",
            s.Body("{\"user\":\"a\",\"password\":\"p\",\"n\":{\"api_key\":\"k\"}}", "application/json"));
        Assert.Equal("a=1&token=%3Credacted%3E", s.Body("a=1&token=zzz", "application/x-www-form-urlencoded"));
    }

    [Fact]
    public void LogTextHidesSecretsInUrlsAndLines()
    {
        var s = Scrubber();
        Assert.Equal("GET https://a.test/x?token=<redacted> failed", s.Text("GET https://a.test/x?token=abc failed"));
        Assert.Equal("password=<redacted>", s.Text("password=hunter2"));
    }

    [Fact]
    public void DefaultListsMatchConformance()
    {
        Assert.Contains("x-logspy-key", LogSpyRedactor.DefaultHeaders);
        Assert.Equal(31, LogSpyRedactor.DefaultKeys.Count);
    }
}
