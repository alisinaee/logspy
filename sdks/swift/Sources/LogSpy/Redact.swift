import Foundation

public enum LogSpyRedactor {
    public static let redacted = "<redacted>"

    public static let defaultHeaders: Set<String> = [
        "authorization",
        "proxy-authorization",
        "cookie",
        "set-cookie",
        "x-api-key",
        "x-auth-token",
        "x-access-token",
        "x-csrf-token",
        "x-xsrf-token",
        "x-session-token",
        "x-session-id",
    ]

    public static let defaultKeys: Set<String> = [
        "password",
        "passwd",
        "pwd",
        "new_password",
        "old_password",
        "current_password",
        "confirm_password",
        "secret",
        "client_secret",
        "client_assertion",
        "private_key",
        "authorization",
        "cookie",
        "set_cookie",
        "jwt",
        "bearer_token",
        "access_token",
        "refresh_token",
        "id_token",
        "auth_token",
        "session_id",
        "session_token",
        "csrf_token",
        "xsrf_token",
        "token",
        "api_key",
        "apikey",
        "otp",
        "pin",
        "cvv",
        "cvv2",
    ]

    /// What is hidden by its shape unless the app says otherwise.
    public static let defaultPatterns: Set<LogSpyPattern> = [
        .jwt, .authScheme, .namedValue, .urlUserinfo, .card,
    ]

    public static func normalizeKey(_ key: String) -> String {
        key.lowercased()
            .replacingOccurrences(of: "_", with: "")
            .replacingOccurrences(of: "-", with: "")
    }

    public static func redactHeaders(
        _ headers: [(String, String)],
        blocked: Set<String> = defaultHeaders
    ) -> [(String, String)] {
        let lowerBlocked = Set(blocked.map { $0.lowercased() })
        return headers.map { name, value in
            (name, lowerBlocked.contains(name.lowercased()) ? redacted : value)
        }
    }

    /// A URL, absolute or relative, without its password and secret parameters,
    /// in the query and in a `#a=b` fragment.
    public static func redactURL(
        _ rawURL: String,
        blocked: Set<String> = defaultKeys
    ) -> String {
        let names = Set(blocked.map(normalizeKey))
        // The last `@` before the path, as browsers read it.
        let url = SecretPatterns.replace(userInfo, in: rawURL) { groups in
            guard let colon = groups[2].firstIndex(of: ":") else { return groups[0] }
            return "\(groups[1])//\(groups[2][..<colon]):%3Credacted%3E@"
        }
        guard let cut = url.firstIndex(where: { $0 == "?" || $0 == "#" }) else { return url }
        return url[..<cut] + SecretPatterns.replace(pair, in: String(url[cut...])) { groups in
            names.contains(normalizeKey(decode(groups[2])))
                ? "\(groups[1])\(groups[2])=%3Credacted%3E"
                : groups[0]
        }
    }

    private static let userInfo = SecretPatterns.regex(
        #"^([a-z][a-z0-9+.-]*:)?//([^/?#]*)@"#, ignoringCase: true
    )
    private static let pair = SecretPatterns.regex("([?#&])([^?#&=]+)=([^&#]+)")
    private static let quotedUserInfo = SecretPatterns.regex(
        #"(https?|wss?)://([^:/?#\s@]+):[^/?#\s@]+@"#, ignoringCase: true
    )
    private static let quotedPair = SecretPatterns.regex(
        #"([?&#;]([^=?&#;\s'"<>,)]+)=)[^&#;\s'"<>,)]+"#
    )

    private static func decode(_ text: String) -> String {
        text.replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? text
    }

    /// `text` with the secrets of the URLs quoted in it hidden.
    static func redactURLs(in text: String, names: Set<String>) -> String {
        var out = text
        if out.contains("://"), out.contains("@") {
            out = SecretPatterns.replace(quotedUserInfo, in: out) { "\($0[1])://\($0[2]):<redacted>@" }
        }
        guard out.contains("=") else { return out }
        return SecretPatterns.replace(quotedPair, in: out) { groups in
            names.contains(normalizeKey(decode(groups[2]))) ? groups[1] + redacted : groups[0]
        }
    }

    public static func redactJSONObject(
        _ object: Any,
        blocked: Set<String> = defaultKeys
    ) -> Any {
        let normalizedBlocked = Set(blocked.map(normalizeKey))
        return redactValue(object, normalizedBlocked: normalizedBlocked)
    }

    private static func redactValue(_ value: Any, normalizedBlocked: Set<String>) -> Any {
        if let dict = value as? [String: Any] {
            var out: [String: Any] = [:]
            for (k, v) in dict {
                if normalizedBlocked.contains(normalizeKey(k)) {
                    out[k] = redacted
                } else {
                    out[k] = redactValue(v, normalizedBlocked: normalizedBlocked)
                }
            }
            return out
        }
        if let array = value as? [Any] {
            return array.map { redactValue($0, normalizedBlocked: normalizedBlocked) }
        }
        return value
    }
}

/// Every rule of one config, applied to what LOGSPY records.
struct LogSpyScrubber: Sendable {
    private let keys: Set<String>
    private let params: Set<String>
    private let names: Set<String>
    private let patterns: Set<LogSpyPattern>

    init(config: LogSpyConfig) {
        keys = Set(config.redactBodyKeys.map(LogSpyRedactor.normalizeKey))
        params = Set(config.redactQueryParams.map(LogSpyRedactor.normalizeKey))
        names = keys.union(params).union(config.redactHeaders.map(LogSpyRedactor.normalizeKey))
        patterns = config.redactPatterns
    }

    /// A log line, an error or a route.
    func text(_ value: String) -> String {
        SecretPatterns.apply(
            LogSpyRedactor.redactURLs(in: value, names: params),
            patterns: patterns,
            names: names
        )
    }

    /// Names with their values: the value of a secret name is hidden.
    func fields(_ values: [String: String]) -> [String: String] {
        var out: [String: String] = [:]
        for (name, value) in values {
            out[name] = !value.isEmpty && SecretPatterns.isSecret(name, keys)
                ? LogSpyRedactor.redacted
                : text(value)
        }
        return out
    }
}
