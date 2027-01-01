using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging;

namespace LogSpy;

/// <summary>An <see cref="ILoggerProvider"/> that sends what the app logs to LOGSPY. A no-op until the client is started.</summary>
public sealed class LogSpyLoggerProvider : ILoggerProvider
{
    private readonly LogSpyClient _client;
    private readonly ConcurrentDictionary<string, LogSpyLogger> _loggers = new();

    public LogSpyLoggerProvider() : this(LogSpyClient.Shared)
    {
    }

    public LogSpyLoggerProvider(LogSpyClient client) => _client = client;

    public ILogger CreateLogger(string categoryName) =>
        _loggers.GetOrAdd(categoryName, name => new LogSpyLogger(name, _client));

    public void Dispose() => _loggers.Clear();
}

internal sealed class LogSpyLogger : ILogger
{
    private readonly string _category;
    private readonly LogSpyClient _client;

    public LogSpyLogger(string category, LogSpyClient client)
    {
        _category = category;
        _client = client;
    }

    public IDisposable? BeginScope<TState>(TState state) where TState : notnull => null;

    public bool IsEnabled(LogLevel logLevel) => logLevel != LogLevel.None && _client.IsActive;

    public void Log<TState>(LogLevel logLevel, EventId eventId, TState state, Exception? exception, Func<TState, Exception?, string> formatter)
    {
        try
        {
            if (!IsEnabled(logLevel)) return;
            var message = formatter(state, exception);
            if (exception is null)
                _client.Log(message, Map(logLevel), _category);
            else
                _client.LogException(exception, $"[{_category}] {message}", Map(logLevel));
        }
        catch
        {
            // Never throw into the host app.
        }
    }

    private static LogSpyLevel Map(LogLevel level) => level switch
    {
        LogLevel.Trace or LogLevel.Debug => LogSpyLevel.Debug,
        LogLevel.Information => LogSpyLevel.Info,
        LogLevel.Warning => LogSpyLevel.Warn,
        _ => LogSpyLevel.Error,
    };
}

public static class LogSpyLoggingExtensions
{
    /// <summary>Adds the LOGSPY provider to the logging builder.</summary>
    public static ILoggingBuilder AddLogSpy(this ILoggingBuilder builder, LogSpyClient? client = null)
    {
        builder.Services.AddSingleton<ILoggerProvider>(_ => new LogSpyLoggerProvider(client ?? LogSpyClient.Shared));
        return builder;
    }
}
