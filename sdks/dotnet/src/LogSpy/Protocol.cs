using System;
using System.Text;

namespace LogSpy;

/// <summary>Wire protocol v1 helpers: names, URLs and markers.</summary>
public static class LogSpyProtocol
{
    private const string IdChars = "0123456789abcdefghijklmnopqrstuvwxyz";

    public static string RandomId(int length = 11)
    {
        var sb = new StringBuilder(length);
        for (var i = 0; i < length; i++) sb.Append(IdChars[Random.Shared.Next(IdChars.Length)]);
        return sb.ToString();
    }

    public static (string Api, bool Secure) NormalizeServer(string server, bool? ssl)
    {
        var trimmed = (server ?? "").Trim().TrimEnd('/');
        if (trimmed.StartsWith("https://", StringComparison.OrdinalIgnoreCase))
            return (trimmed.Substring("https://".Length), ssl ?? true);
        if (trimmed.StartsWith("http://", StringComparison.OrdinalIgnoreCase))
            return (trimmed.Substring("http://".Length), ssl ?? false);
        return (trimmed, ssl ?? false);
    }

    /// <summary><c>{os}/{osVersion} logspy-dotnet/{version}</c></summary>
    public static string DeviceName(string os, string osVersion = "0", string version = LogSpyVersion.Value)
    {
        var cleanOs = os.Trim().ToLowerInvariant();
        var cleanVersion = osVersion.Trim();
        return $"{cleanOs}/{(cleanVersion.Length == 0 ? "0" : cleanVersion)} {LogSpyVersion.SdkId}/{version}";
    }

    public static string RoomCreateUrl(LogSpyOptions options, string deviceName)
    {
        var (api, secure) = NormalizeServer(options.Server, options.Ssl);
        return $"{(secure ? "https" : "http")}://{api}/api/v1/room/create"
            + $"?name={Uri.EscapeDataString(deviceName)}&group={Uri.EscapeDataString(options.Project)}"
            + $"&title={Uri.EscapeDataString(options.Title ?? deviceName)}";
    }

    public static string RoomJoinUrl(LogSpyOptions options, string address, string clientId)
    {
        var (api, secure) = NormalizeServer(options.Server, options.Ssl);
        var secret = options.Secret ?? "";
        return $"{(secure ? "wss" : "ws")}://{api}/api/v1/ws/room/join"
            + $"?address={Uri.EscapeDataString(address)}&name={Uri.EscapeDataString("client:" + clientId)}"
            + $"&userId=Client&forceCreate=true&useSecret={(secret.Length == 0 ? "false" : "true")}"
            + $"&secret={Uri.EscapeDataString(secret)}";
    }

    public static string SettingsUrl(LogSpyOptions options)
    {
        var (api, secure) = NormalizeServer(options.Server, options.Ssl);
        return $"{(secure ? "https" : "http")}://{api}/api/v1/settings?project={Uri.EscapeDataString(options.Project)}";
    }

    /// <summary><c>[ROUTE]\x1f&lt;op&gt;\x1f&lt;kind&gt;\x1f&lt;name&gt;\x1f&lt;address&gt;\x1f\x1f&lt;timeMs&gt;</c></summary>
    public static string RouteMarker(string operation, string kind, string name, string address, long? timeMs = null) =>
        string.Join("\u001F", "[ROUTE]", operation, kind, name, address, "", (timeMs ?? NowMs()).ToString());

    public static long NowMs() => DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();

    public static (string Os, string Version) CurrentPlatform()
    {
        var v = Environment.OSVersion.Version;
        var version = $"{v.Major}.{v.Minor}";
        if (OperatingSystem.IsAndroid()) return ("android", version);
        if (OperatingSystem.IsIOS()) return ("ios", version);
        if (OperatingSystem.IsMacOS()) return ("macos", version);
        if (OperatingSystem.IsWindows()) return ("windows", version);
        return ("linux", version);
    }
}
