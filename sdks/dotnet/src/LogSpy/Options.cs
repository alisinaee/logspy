using System.Collections.Generic;

namespace LogSpy;

public enum LogSpyLevel
{
    Debug,
    Log,
    Info,
    Warn,
    Error,
}

public enum LogSpyTracking
{
    Always,
    OnDemand,
}

/// <summary>
/// LOGSPY options. Nothing runs unless <see cref="Enabled"/> is true and
/// <see cref="Server"/> is not empty.
/// </summary>
public sealed class LogSpyOptions
{
    /// <summary>Off by default: no hooks, no sockets, no buffers.</summary>
    public bool Enabled { get; set; }

    /// <summary>LOGSPY server, such as <c>192.168.1.20:6752</c> or <c>https://host/logspy</c>.</summary>
    public string Server { get; set; } = "";

    public string Project { get; set; } = "default";

    /// <summary>Forces TLS on or off. Null follows the scheme of <see cref="Server"/>, else off.</summary>
    public bool? Ssl { get; set; }

    public string? Secret { get; set; }

    /// <summary>Sent as <c>X-LogSpy-Key</c> when the settings are read.</summary>
    public string? IngestKey { get; set; }

    public string? Title { get; set; }

    /// <summary>Overrides the detected OS: android, ios, ipados, macos, windows, linux or web.</summary>
    public string? Os { get; set; }

    public string? OsVersion { get; set; }

    public LogSpyTracking Tracking { get; set; } = LogSpyTracking.Always;

    public bool RemoteControl { get; set; } = true;

    /// <summary>Hook AppDomain.UnhandledException and TaskScheduler.UnobservedTaskException when started.</summary>
    public bool CaptureUnhandledExceptions { get; set; } = true;

    public ISet<string> RedactHeaders { get; set; } = new HashSet<string>(LogSpyRedactor.DefaultHeaders);

    public ISet<string> RedactBodyKeys { get; set; } = new HashSet<string>(LogSpyRedactor.DefaultKeys);

    public ISet<string> RedactQueryParams { get; set; } = new HashSet<string>(LogSpyRedactor.DefaultKeys);

    /// <summary>Kinds of secrets found by their shape in any text.</summary>
    public ISet<LogSpyPattern> RedactPatterns { get; set; } = new HashSet<LogSpyPattern>(LogSpyRedactor.DefaultPatterns);

    /// <summary>Of a longer text body only the start is sent.</summary>
    public int MaxBodyBytes { get; set; } = 2 * 1024 * 1024;

    internal LogSpyOptions Clone() => new()
    {
        Enabled = Enabled,
        Server = Server,
        Project = Project,
        Ssl = Ssl,
        Secret = Secret,
        IngestKey = IngestKey,
        Title = Title,
        Os = Os,
        OsVersion = OsVersion,
        Tracking = Tracking,
        RemoteControl = RemoteControl,
        CaptureUnhandledExceptions = CaptureUnhandledExceptions,
        RedactHeaders = new HashSet<string>(RedactHeaders),
        RedactBodyKeys = new HashSet<string>(RedactBodyKeys),
        RedactQueryParams = new HashSet<string>(RedactQueryParams),
        RedactPatterns = new HashSet<LogSpyPattern>(RedactPatterns),
        MaxBodyBytes = MaxBodyBytes,
    };

    internal bool IsActive => Enabled && !string.IsNullOrWhiteSpace(Server);
}
