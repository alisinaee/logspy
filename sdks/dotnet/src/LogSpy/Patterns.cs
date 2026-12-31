using System;
using System.Collections.Generic;
using System.Text;
using System.Text.RegularExpressions;

namespace LogSpy;

/// <summary>A kind of secret LOGSPY finds by its shape in any text.</summary>
public enum LogSpyPattern
{
    /// <summary>JSON web tokens, signed or not.</summary>
    Jwt,
    /// <summary>The credential after <c>Bearer</c> or <c>Basic</c>.</summary>
    AuthScheme,
    /// <summary>The value in <c>name=value</c>, <c>name: value</c> or <c>"name":"value"</c> for a secret name.</summary>
    NamedValue,
    /// <summary>The password in <c>scheme://user:password@host</c>.</summary>
    UrlUserinfo,
    /// <summary>Payment card numbers, checked with the Luhn sum.</summary>
    Card,
    /// <summary>Phone numbers. Off by default.</summary>
    Phone,
    /// <summary>Iranian national ids with a valid check digit. Off by default.</summary>
    IranNationalId,
}

public static class LogSpyPatterns
{
    /// <summary>The wire id of a pattern, such as <c>auth_scheme</c>.</summary>
    public static string Id(LogSpyPattern pattern) => pattern switch
    {
        LogSpyPattern.Jwt => "jwt",
        LogSpyPattern.AuthScheme => "auth_scheme",
        LogSpyPattern.NamedValue => "named_value",
        LogSpyPattern.UrlUserinfo => "url_userinfo",
        LogSpyPattern.Card => "card",
        LogSpyPattern.Phone => "phone",
        _ => "iran_national_id",
    };

    public static bool TryParse(string id, out LogSpyPattern pattern)
    {
        foreach (LogSpyPattern candidate in Enum.GetValues(typeof(LogSpyPattern)))
        {
            if (Id(candidate) == id)
            {
                pattern = candidate;
                return true;
            }
        }

        pattern = default;
        return false;
    }
}

// A port of packages/logspy/lib/src/rules/patterns.dart (as the Swift and JS
// SDKs). Tested with packages/logspy/test/format/vectors.json. .NET strings are
// UTF-16, as in Dart.
internal static class SecretPatterns
{
    public const string Redacted = "<redacted>";
    private const string RedactedInUrl = "%3Credacted%3E";

    private static readonly Regex DataUrl = Rx(@"data:[\w/+.-]{0,100};base64,[A-Za-z0-9+/=]*");
    private static readonly Regex Scheme = Rx(@"(bearer|basic)( +)([A-Za-z0-9._~+/=-]+)", ignoreCase: true);
    private static readonly Regex UserInfo = Rx(@"://([^:/?#\s@""'<>]*):[^/?#\s""']*@");

    public static Regex Rx(string pattern, bool ignoreCase = false) =>
        new(pattern, RegexOptions.CultureInvariant | (ignoreCase ? RegexOptions.IgnoreCase : RegexOptions.None));

    /// <summary><paramref name="text"/> with what <paramref name="patterns"/> find replaced. <paramref name="names"/> are normalized secret names.</summary>
    public static string Apply(string text, ISet<LogSpyPattern> patterns, ISet<string> names)
    {
        if (text.Length == 0 || patterns.Count == 0 || text.StartsWith("data:", StringComparison.Ordinal)) return text;
        if (!text.Contains(";base64,", StringComparison.Ordinal)) return ApplyAll(text, patterns, names);
        var sb = new StringBuilder();
        var from = 0;
        foreach (Match match in DataUrl.Matches(text))
        {
            sb.Append(ApplyAll(text.Substring(from, match.Index - from), patterns, names));
            sb.Append(match.Value);
            from = match.Index + match.Length;
        }

        return sb.Append(ApplyAll(text.Substring(from), patterns, names)).ToString();
    }

    private static string ApplyAll(string text, ISet<LogSpyPattern> patterns, ISet<string> names)
    {
        var o = text;
        if (patterns.Contains(LogSpyPattern.Jwt) && o.Contains("eyJ", StringComparison.Ordinal)) o = HideJwt(o) ?? o;
        if (patterns.Contains(LogSpyPattern.AuthScheme)) o = HideAuthScheme(o);
        if (patterns.Contains(LogSpyPattern.NamedValue)) o = HideNamedValues(o, names) ?? o;
        if (patterns.Contains(LogSpyPattern.UrlUserinfo) && o.Contains("://", StringComparison.Ordinal))
            o = UserInfo.Replace(o, m => "://" + m.Groups[1].Value + ":<redacted>@");
        return HideNumbers(o, patterns) ?? o;
    }

    public static string NormalizeKey(string key) =>
        key.ToLowerInvariant().Replace("_", "").Replace("-", "");

    /// <summary>Also <c>auth.token</c>: the last part of a dotted name counts.</summary>
    public static bool IsSecret(string name, ISet<string> names)
    {
        if (names.Contains(NormalizeKey(name))) return true;
        var dot = name.LastIndexOf('.');
        return dot >= 0 && names.Contains(NormalizeKey(name.Substring(dot + 1)));
    }

    // Splices replacements into a text; null when there are none.
    private sealed class Edit
    {
        private readonly string _text;
        private readonly StringBuilder _out = new();
        private int _copied;

        public Edit(string text) => _text = text;

        public void Replace(int start, int end)
        {
            _out.Append(_text, _copied, start - _copied).Append(Redacted);
            _copied = end;
        }

        public string? Result => _copied == 0 ? null : _out.ToString() + _text.Substring(_copied);
    }

    private static bool IsBlank(char c) => c == ' ' || c == '\t';
    private static bool IsDigit(char c) => c >= '0' && c <= '9';
    private static bool IsLetter(char c) => (c | 0x20) >= 'a' && (c | 0x20) <= 'z';
    private static bool IsAlnum(char c) => IsDigit(c) || IsLetter(c);
    // A base64url character.
    private static bool IsToken(char c) => IsAlnum(c) || c == '_' || c == '-';
    private static bool IsNameChar(char c) => IsToken(c) || c == '.';

    private static bool Starts(string s, string with, int index) =>
        index >= 0 && index + with.Length <= s.Length && string.CompareOrdinal(s, index, with, 0, with.Length) == 0;

    private static int TokenEnd(string s, int from)
    {
        var i = from;
        while (i < s.Length && IsToken(s[i])) i++;
        return i;
    }

    private static string? HideJwt(string s)
    {
        var edit = new Edit(s);
        var i = 0;
        while (i + 3 <= s.Length)
        {
            if (!Starts(s, "eyJ", i))
            {
                i++;
                continue;
            }

            var start = i;
            i = TokenEnd(s, start);
            if (!Starts(s, ".eyJ", i)) continue;
            var end = TokenEnd(s, i + 1);
            var more = 0;
            // The signature, which may be empty, or the other parts of a JWE.
            while (more < 3 && end < s.Length && s[end] == '.')
            {
                end = TokenEnd(s, end + 1);
                more++;
            }

            if (more == 0) continue;
            edit.Replace(start, end);
            i = end;
        }

        return edit.Result;
    }

    private static string HideAuthScheme(string s) => Scheme.Replace(s, m =>
    {
        // A full stop ends the sentence, not the credential.
        var value = m.Groups[3].Value.TrimEnd('.');
        if (value.Length < 8) return m.Value;
        var anyNonLetter = false;
        foreach (var c in value)
        {
            if (!IsLetter(c))
            {
                anyNonLetter = true;
                break;
            }
        }

        var upper = false;
        var lower = false;
        for (var k = 1; k < value.Length; k++)
        {
            if (value[k] >= 'A' && value[k] <= 'Z') upper = true;
            if (value[k] >= 'a' && value[k] <= 'z') lower = true;
        }

        // Prose such as `Bearer authentication failed` stays.
        if (!(anyNonLetter || (upper && lower))) return m.Value;
        return m.Groups[1].Value + m.Groups[2].Value + Redacted + m.Groups[3].Value.Substring(value.Length);
    });

    // What ends a value without quotes: space, `,` `;` `&` `}` `]` `)`.
    private static bool EndsBare(char c) =>
        c == ' ' || (c >= '\t' && c <= '\r') || c == ',' || c == ';' || c == '&' || c == '}' || c == ']' || c == ')';

    // Their value is the whole line.
    private static readonly HashSet<string> WholeLine = new() { "authorization", "proxyauthorization", "cookie", "setcookie" };
    private static readonly HashSet<string> Kept = new() { "null", "true", "false" };

    private static string? HideNamedValues(string s, ISet<string> names)
    {
        var edit = new Edit(s);
        var length = s.Length;
        var i = -1;
        while (i + 1 < length)
        {
            i++;
            var separator = s[i];
            if (separator != ':' && separator != '=') continue;
            // The scheme of a URL.
            if (separator == ':' && Starts(s, "//", i + 1)) continue;

            // The name, backwards: `name=`, `name :`, `"name":`, `\"name\":`.
            var j = i - 1;
            while (j >= 0 && IsBlank(s[j])) j--;
            if (j >= 0 && (s[j] == '"' || s[j] == '\''))
            {
                j--;
                while (j >= 0 && s[j] == '\\') j--;
            }

            var nameEnd = j + 1;
            while (j >= 0 && nameEnd - j <= 128 && IsNameChar(s[j])) j--;
            var nameStart = j + 1;
            if (nameStart >= nameEnd) continue;
            var name = s.Substring(nameStart, nameEnd - nameStart);
            if (!IsSecret(name, names)) continue;
            var dot = name.LastIndexOf('.');
            if (dot >= 0) name = name.Substring(dot + 1);

            var start = i + 1;
            while (start < length && IsBlank(s[start])) start++;
            var quote = start;
            while (quote < length && s[quote] == '\\') quote++;
            if (quote < length && (s[quote] == '"' || s[quote] == '\''))
            {
                var from = quote + 1;
                var closing = ClosingQuote(s, from, s[quote], quote - start);
                if (closing > from && !Starts(s, Redacted, from))
                {
                    edit.Replace(from, closing);
                    i = closing - 1;
                }

                continue;
            }

            if (start >= length) continue;
            if (Starts(s, Redacted, start) || Starts(s, RedactedInUrl, start)) continue;

            var end = start;
            // `?cookie=a&page=1` is a query, where the value ends at the `&`.
            var inQuery = separator == '=' && nameStart > 0 && (s[nameStart - 1] == '?' || s[nameStart - 1] == '&');
            if (s[start] == '{' || s[start] == '[')
            {
                end = BlockEnd(s, start);
                // Nothing in it.
                if (end - start <= 2) continue;
            }
            else if (!inQuery && WholeLine.Contains(NormalizeKey(name)))
            {
                while (end < length && s[end] != '\n' && s[end] != '\r') end++;
                while (end > start && IsBlank(s[end - 1])) end--;
            }
            else
            {
                while (end < length && !EndsBare(s[end])) end++;
            }

            if (end <= start) continue;
            if (end - start <= 5 && Kept.Contains(s.Substring(start, end - start))) continue;
            edit.Replace(start, end);
            i = end - 1;
        }

        return edit.Result;
    }

    // Where the quoted value that starts at `from` ends. With `escapes`
    // backslashes before its quote, as in JSON inside a string, it ends at a
    // quote with that many; a quote inside the value has more.
    private static int ClosingQuote(string s, int from, char quote, int escapes)
    {
        var slashes = 0;
        for (var i = from; i < s.Length; i++)
        {
            if (s[i] == '\\')
            {
                slashes++;
            }
            else
            {
                if (s[i] == quote && slashes % (2 * escapes + 2) == escapes) return i - escapes;
                slashes = 0;
            }
        }

        return s.Length;
    }

    // The index after the `{…}` or `[…]` that opens at `start`.
    private static int BlockEnd(string s, int start)
    {
        var depth = 0;
        var i = start;
        while (i < s.Length)
        {
            switch (s[i])
            {
                case '"':
                    i = ClosingQuote(s, i + 1, '"', 0);
                    break;
                case '{':
                case '[':
                    depth++;
                    break;
                case '}':
                case ']':
                    depth--;
                    if (depth == 0) return i + 1;
                    break;
            }

            i++;
        }

        return s.Length;
    }

    // Card numbers, phone numbers and national ids.
    private static string? HideNumbers(string s, ISet<LogSpyPattern> patterns)
    {
        var card = patterns.Contains(LogSpyPattern.Card);
        var phone = patterns.Contains(LogSpyPattern.Phone);
        var national = patterns.Contains(LogSpyPattern.IranNationalId);
        if (!card && !phone && !national) return null;
        var edit = new Edit(s);
        var length = s.Length;

        bool LetterBefore(int start) => start > 0 && (IsLetter(s[start - 1]) || s[start - 1] == '.');
        // A full stop at the end of a sentence is not a decimal point.
        bool LetterAfter(int end) =>
            end < length && (IsLetter(s[end]) || (s[end] == '.' && end + 1 < length && IsAlnum(s[end + 1])));

        var i = 0;
        while (i < length)
        {
            if (!IsDigit(s[i]))
            {
                i++;
                continue;
            }

            // Digits with single spaces or dashes between them, as groups.
            var start = i;
            var groups = new List<(int From, int To)>();
            var digits = 0;
            var group = i;
            while (true)
            {
                while (i < length && IsDigit(s[i])) i++;
                groups.Add((group, i));
                digits += i - group;
                if (!(i + 1 < length && (s[i] == ' ' || s[i] == '-') && IsDigit(s[i + 1]))) break;
                i++;
                group = i;
            }

            if (digits < 9) continue;
            var end = i;
            var glued = LetterBefore(start) || LetterAfter(end);
            if (card && !glued && IsCard(s, start, end, digits))
            {
                edit.Replace(start, end);
                continue;
            }

            if (phone && !LetterAfter(end))
            {
                if (start > 0 && s[start - 1] == '+' && digits <= 15)
                {
                    edit.Replace(start - 1, end);
                    continue;
                }

                if (!glued && digits == 11 && Starts(s, "09", start))
                {
                    edit.Replace(start, end);
                    continue;
                }
            }

            // One group on its own, next to other numbers.
            foreach (var (from, to) in groups)
            {
                if (LetterBefore(from) || LetterAfter(to)) continue;
                var size = to - from;
                if ((card && groups.Count > 1 && IsCard(s, from, to, size))
                    || (phone && size == 11 && Starts(s, "09", from))
                    || (national && size == 10 && IsNationalId(s, from)))
                {
                    edit.Replace(from, to);
                }
            }
        }

        return edit.Result;
    }

    // 13 to 19 digits that start with 2 to 6 and pass the Luhn sum. A time in
    // milliseconds starts with 1.
    private static bool IsCard(string s, int start, int end, int digits)
    {
        if (digits < 13 || digits > 19 || s[start] < '2' || s[start] > '6') return false;
        var sum = 0;
        var odd = false;
        for (var k = end - 1; k >= start; k--)
        {
            if (!IsDigit(s[k])) continue;
            var d = s[k] - '0';
            if (odd) d = d * 2 > 9 ? d * 2 - 9 : d * 2;
            sum += d;
            odd = !odd;
        }

        return sum % 10 == 0;
    }

    private static bool IsNationalId(string s, int start)
    {
        var digits = new int[10];
        for (var k = 0; k < 10; k++) digits[k] = s[start + k] - '0';
        if (new HashSet<int>(digits).Count == 1) return false;
        var sum = 0;
        for (var k = 0; k < 9; k++) sum += digits[k] * (10 - k);
        var rest = sum % 11;
        return digits[9] == (rest < 2 ? rest : 11 - rest);
    }
}
