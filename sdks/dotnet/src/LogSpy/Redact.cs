using System;
using System.Collections.Generic;
using System.Linq;
using System.Text;
using System.Text.Encodings.Web;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;

namespace LogSpy;

public static class LogSpyRedactor
{
    public const string Redacted = "<redacted>";

    public static readonly IReadOnlyCollection<string> DefaultHeaders = new[]
    {
        "authorization", "proxy-authorization", "cookie", "set-cookie", "x-api-key", "x-auth-token",
        "x-access-token", "x-csrf-token", "x-xsrf-token", "x-session-token", "x-session-id", "x-logspy-key",
    };

    public static readonly IReadOnlyCollection<string> DefaultKeys = new[]
    {
        "password", "passwd", "pwd", "new_password", "old_password", "current_password", "confirm_password",
        "secret", "client_secret", "client_assertion", "private_key", "authorization", "cookie", "set_cookie",
        "jwt", "bearer_token", "access_token", "refresh_token", "id_token", "auth_token", "session_id",
        "session_token", "csrf_token", "xsrf_token", "token", "api_key", "apikey", "otp", "pin", "cvv", "cvv2",
    };

    /// <summary>What is hidden by its shape unless the app says otherwise.</summary>
    public static readonly IReadOnlyCollection<LogSpyPattern> DefaultPatterns = new[]
    {
        LogSpyPattern.Jwt, LogSpyPattern.AuthScheme, LogSpyPattern.NamedValue, LogSpyPattern.UrlUserinfo, LogSpyPattern.Card,
    };

    /// <summary>Lower case, without <c>_</c> and <c>-</c>.</summary>
    public static string NormalizeKey(string key) => SecretPatterns.NormalizeKey(key);

    public static IList<KeyValuePair<string, string>> RedactHeaders(
        IEnumerable<KeyValuePair<string, string>> headers, IEnumerable<string>? blocked = null)
    {
        var set = new HashSet<string>((blocked ?? DefaultHeaders).Select(h => h.ToLowerInvariant()));
        return headers
            .Select(h => new KeyValuePair<string, string>(h.Key, set.Contains(h.Key.ToLowerInvariant()) ? Redacted : h.Value))
            .ToList();
    }

    /// <summary>A URL, absolute or relative, without its password and secret parameters, in the query and in a <c>#a=b</c> fragment.</summary>
    public static string RedactUrl(string rawUrl, IEnumerable<string>? blocked = null) =>
        RedactUrl(rawUrl, new HashSet<string>((blocked ?? DefaultKeys).Select(NormalizeKey)), normalized: true);

    // The last `@` before the path, as browsers read it.
    private static readonly Regex UserInfo = SecretPatterns.Rx(@"^([a-z][a-z0-9+.-]*:)?//([^/?#]*)@", ignoreCase: true);
    private static readonly Regex Pair = SecretPatterns.Rx("([?#&])([^?#&=]+)=([^&#]+)");
    private static readonly Regex QuotedUserInfo = SecretPatterns.Rx(@"(https?|wss?)://([^:/?#\s@]+):[^/?#\s@]+@", ignoreCase: true);
    private static readonly Regex QuotedPair = SecretPatterns.Rx(@"([?&#;]([^=?&#;\s'""<>,)]+)=)[^&#;\s'""<>,)]+");

    internal static string RedactUrl(string rawUrl, ISet<string> names, bool normalized)
    {
        _ = normalized;
        var url = UserInfo.Replace(rawUrl, m =>
        {
            var colon = m.Groups[2].Value.IndexOf(':');
            return colon < 0 ? m.Value : m.Groups[1].Value + "//" + m.Groups[2].Value.Substring(0, colon) + ":%3Credacted%3E@";
        });
        var cut = url.IndexOfAny(new[] { '?', '#' });
        if (cut < 0) return url;
        return url.Substring(0, cut) + Pair.Replace(url.Substring(cut), m =>
            names.Contains(NormalizeKey(Decode(m.Groups[2].Value)))
                ? m.Groups[1].Value + m.Groups[2].Value + "=%3Credacted%3E"
                : m.Value);
    }

    internal static string Decode(string text)
    {
        try
        {
            return Uri.UnescapeDataString(text.Replace('+', ' '));
        }
        catch
        {
            return text;
        }
    }

    /// <summary><paramref name="text"/> with the secrets of the URLs quoted in it hidden.</summary>
    internal static string RedactUrlsInText(string text, ISet<string> names)
    {
        var o = text;
        if (o.Contains("://", StringComparison.Ordinal) && o.Contains('@'))
            o = QuotedUserInfo.Replace(o, m => m.Groups[1].Value + "://" + m.Groups[2].Value + ":<redacted>@");
        if (!o.Contains('=')) return o;
        return QuotedPair.Replace(o, m =>
            names.Contains(NormalizeKey(Decode(m.Groups[2].Value))) ? m.Groups[1].Value + Redacted : m.Value);
    }
}

/// <summary>Every rule of one set of options, applied to what LOGSPY records.</summary>
internal sealed class LogSpyScrubber
{
    private static readonly JsonSerializerOptions JsonOut = new() { Encoder = JavaScriptEncoder.UnsafeRelaxedJsonEscaping };

    private readonly HashSet<string> _keys;
    private readonly HashSet<string> _params;
    private readonly HashSet<string> _names;
    private readonly HashSet<LogSpyPattern> _patterns;

    public LogSpyScrubber(LogSpyOptions options)
    {
        _keys = new HashSet<string>(options.RedactBodyKeys.Select(LogSpyRedactor.NormalizeKey));
        _params = new HashSet<string>(options.RedactQueryParams.Select(LogSpyRedactor.NormalizeKey));
        _names = new HashSet<string>(_keys.Union(_params).Union(options.RedactHeaders.Select(LogSpyRedactor.NormalizeKey)));
        _patterns = new HashSet<LogSpyPattern>(options.RedactPatterns);
    }

    /// <summary>A log line, an error or a route. Fails closed.</summary>
    public string Text(string? value)
    {
        if (string.IsNullOrEmpty(value)) return value ?? "";
        try
        {
            return SecretPatterns.Apply(LogSpyRedactor.RedactUrlsInText(value, _params), _patterns, _names);
        }
        catch
        {
            return LogSpyRedactor.Redacted;
        }
    }

    public bool IsSecret(string name) => SecretPatterns.IsSecret(name, _keys);

    /// <summary>Names with their values: the value of a secret name is hidden.</summary>
    public Dictionary<string, string> Fields(IEnumerable<KeyValuePair<string, string>> values)
    {
        var o = new Dictionary<string, string>();
        foreach (var (name, value) in values)
            o[name] = value.Length > 0 && IsSecret(name) ? LogSpyRedactor.Redacted : Text(value);
        return o;
    }

    public List<KeyValuePair<string, string>> Headers(IEnumerable<KeyValuePair<string, string>> headers)
    {
        var blocked = new HashSet<string>(_names);
        return headers.Select(h => new KeyValuePair<string, string>(
            h.Key,
            blocked.Contains(LogSpyRedactor.NormalizeKey(h.Key)) ? LogSpyRedactor.Redacted : Text(h.Value))).ToList();
    }

    public string Url(string url)
    {
        try
        {
            return SecretPatterns.Apply(LogSpyRedactor.RedactUrl(url, _params, normalized: true), _patterns, _names);
        }
        catch
        {
            return LogSpyRedactor.Redacted;
        }
    }

    /// <summary>A request or response body.</summary>
    public string Body(string value, string contentType = "")
    {
        if (value.Length == 0) return value;
        try
        {
            var type = contentType.ToLowerInvariant();
            var o = value;
            if (type.Contains("json", StringComparison.Ordinal) || LooksLikeJson(value)) o = RedactJson(value) ?? value;
            else if (type.Contains("x-www-form-urlencoded", StringComparison.Ordinal)) o = RedactForm(value);
            return SecretPatterns.Apply(o, _patterns, _names);
        }
        catch
        {
            return LogSpyRedactor.Redacted;
        }
    }

    private static bool LooksLikeJson(string value)
    {
        foreach (var c in value)
        {
            if (char.IsWhiteSpace(c)) continue;
            return c == '{' || c == '[';
        }

        return false;
    }

    private string? RedactJson(string text)
    {
        JsonNode? node;
        try
        {
            node = JsonNode.Parse(text);
        }
        catch
        {
            return null;
        }

        if (node is null) return null;
        node = Walk(node);
        return node?.ToJsonString(JsonOut);
    }

    private JsonNode? Walk(JsonNode node)
    {
        switch (node)
        {
            case JsonObject obj:
                foreach (var key in obj.Select(p => p.Key).ToList())
                {
                    var child = obj[key];
                    if (_keys.Contains(LogSpyRedactor.NormalizeKey(key)))
                        obj[key] = JsonValue.Create(LogSpyRedactor.Redacted);
                    else if (child is not null) obj[key] = Walk(child);
                }

                return obj;
            case JsonArray arr:
                for (var i = 0; i < arr.Count; i++)
                {
                    var child = arr[i];
                    if (child is not null) arr[i] = Walk(child);
                }

                return arr;
            default:
                return node;
        }
    }

    private string RedactForm(string text) => string.Join("&", text.Split('&').Select(pair =>
    {
        var eq = pair.IndexOf('=');
        if (eq <= 0) return pair;
        var name = pair.Substring(0, eq);
        return _params.Contains(LogSpyRedactor.NormalizeKey(LogSpyRedactor.Decode(name))) || _keys.Contains(LogSpyRedactor.NormalizeKey(LogSpyRedactor.Decode(name)))
            ? name + "=%3Credacted%3E"
            : pair;
    }));

    /// <summary>The parts of one log call, with what a secret name before them hides.</summary>
    public List<object?> Parts(IReadOnlyList<object?> values)
    {
        try
        {
            return HideSplitParts(values);
        }
        catch
        {
            return new List<object?> { LogSpyRedactor.Redacted };
        }
    }

    private static bool SaysNothing(object? v) => v is null || v is bool || (v is string s && s.Length == 0);

    private List<object?> HideSplitParts(IReadOnlyList<object?> parts)
    {
        if (parts.Count < 2 || !_patterns.Contains(LogSpyPattern.NamedValue)) return new List<object?>(parts);
        var formatted = FormatHides(parts);
        var o = new List<object?>(parts.Count);
        for (var i = 0; i < parts.Count; i++)
        {
            o.Add(i > 0 && !SaysNothing(parts[i]) && (formatted.Contains(i) || NamesNext(parts[i - 1]))
                ? LogSpyRedactor.Redacted
                : parts[i]);
        }

        return o;
    }

    private static readonly Regex FormatSpec = SecretPatterns.Rx("%(?:%|[sdifoOc])");
    private static readonly Regex TrailingQuotes = SecretPatterns.Rx(@"[""'\\]+$");
    private static readonly Regex Separated = SecretPatterns.Rx(@"[:=]\s*$");

    // `console.log('user %s token: %s', name, token)`: which parts fill a place
    // that stands right after a secret name.
    private HashSet<int> FormatHides(IReadOnlyList<object?> parts)
    {
        var hidden = new HashSet<int>();
        if (parts[0] is not string format || !format.Contains('%')) return hidden;
        var next = 1;
        foreach (Match match in FormatSpec.Matches(format))
        {
            if (match.Value == "%%") continue;
            var before = TrailingQuotes.Replace(format.Substring(0, match.Index), "");
            if (Separated.IsMatch(before) && NamesNext(before)) hidden.Add(next);
            next++;
        }

        return hidden;
    }

    private static bool IsNameChar(char c) => char.IsAsciiLetterOrDigit(c) || c == '_' || c == '-' || c == '.';

    // `token`, `my password =`, `got accessToken: `.
    private bool NamesNext(object? part)
    {
        if (part is not string raw) return false;
        var text = raw.Trim();
        var end = text.Length;
        if (end == 0) return false;
        var last = text[end - 1];
        var separated = last == ':' || last == '=';
        if (separated)
        {
            var j = end - 2;
            while (j >= 0 && (text[j] == ' ' || text[j] == '\t')) j--;
            if (j >= 0 && (text[j] == '"' || text[j] == '\''))
            {
                j--;
                while (j >= 0 && text[j] == '\\') j--;
            }

            end = j + 1;
        }

        var start = end;
        while (start > 0 && end - start <= 128 && IsNameChar(text[start - 1])) start--;
        if (start == end) return false;
        // Without a `:` or `=`, only the name on its own: not `refresh the token`.
        if (!separated && start > 0) return false;
        return SecretPatterns.IsSecret(text.Substring(start, end - start), _names);
    }
}
