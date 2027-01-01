using System.Linq;
using LogSpy;
using Xunit;

namespace LogSpy.Tests;

public class ProtocolTests
{
    [Fact]
    public void DeviceNameFollowsTheRoomFormat() =>
        Assert.Equal("ios/18.0 logspy-dotnet/0.1.0", LogSpyProtocol.DeviceName("iOS", "18.0"));

    [Fact]
    public void UnknownOsVersionIsZero() =>
        Assert.Equal("linux/0 logspy-dotnet/0.1.0", LogSpyProtocol.DeviceName("linux", " "));

    [Fact]
    public void VersionAndSdkId()
    {
        Assert.Equal("0.1.0", LogSpyVersion.Value);
        Assert.Equal("logspy-dotnet", LogSpyVersion.SdkId);
    }

    [Theory]
    [InlineData("192.168.1.20:6752", null, "192.168.1.20:6752", false)]
    [InlineData("https://host/logspy/", null, "host/logspy", true)]
    [InlineData("http://host", true, "host", true)]
    public void ServerIsNormalized(string server, bool? ssl, string api, bool secure) =>
        Assert.Equal((api, secure), LogSpyProtocol.NormalizeServer(server, ssl));

    [Fact]
    public void UrlsFollowTheProtocol()
    {
        var o = new LogSpyOptions { Enabled = true, Server = "10.0.0.2:6752", Project = "shop", Secret = "s p" };
        var create = LogSpyProtocol.RoomCreateUrl(o, "linux/6.1 logspy-dotnet/0.1.0");
        Assert.StartsWith("http://10.0.0.2:6752/api/v1/room/create?name=", create);
        Assert.Contains("&group=shop&title=", create);
        var join = LogSpyProtocol.RoomJoinUrl(o, "addr", "abc");
        Assert.StartsWith("ws://10.0.0.2:6752/api/v1/ws/room/join?address=addr&name=client%3Aabc&userId=Client&forceCreate=true&useSecret=true&secret=s%20p", join);
    }

    [Fact]
    public void RouteMarkerHasSevenParts()
    {
        var parts = LogSpyProtocol.RouteMarker("push", "page", "Home", "/home", 42).Split('\u001F');
        Assert.Equal(new[] { "[ROUTE]", "push", "page", "Home", "/home", "", "42" }, parts);
    }

    [Fact]
    public void RandomIdIsBase36Of11()
    {
        var id = LogSpyProtocol.RandomId();
        Assert.Equal(11, id.Length);
        Assert.All(id, c => Assert.True(char.IsAsciiLetterLower(c) || char.IsAsciiDigit(c)));
    }

    [Fact]
    public void RingBufferKeepsTheLastAndReplaysAfterAnId()
    {
        var b = new LogSpyRingBuffer(maxItems: 3);
        for (var i = 1; i <= 5; i++) b.Append("id" + i, "m" + i);
        Assert.Equal(3, b.Count);
        Assert.Equal(new[] { "m3", "m4", "m5" }, b.Since(null));
        Assert.Equal(new[] { "m5" }, b.Since("id4"));
        Assert.Empty(b.Since("id5"));
        Assert.Equal(new[] { "m3", "m4", "m5" }, b.Since("unknown"));
        Assert.Equal(3, b.Since("").Count());
    }

    [Fact]
    public void RingBufferHonoursTheByteCap()
    {
        var b = new LogSpyRingBuffer(maxItems: 100, maxBytes: 100);
        for (var i = 0; i < 10; i++) b.Append("id" + i, new string('x', 20));
        Assert.True(b.Count < 10);
        Assert.True(b.Count >= 1);
    }
}
