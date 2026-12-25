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

    public static func redactURL(
        _ rawURL: String,
        blocked: Set<String> = defaultKeys
    ) -> String {
        guard var components = URLComponents(string: rawURL) else {
            return rawURL
        }
        var changed = false
        if components.password != nil {
            components.password = redacted
            changed = true
        }
        let normalizedBlocked = Set(blocked.map(normalizeKey))
        if let items = components.queryItems {
            components.queryItems = items.map { item in
                if normalizedBlocked.contains(normalizeKey(item.name)) {
                    changed = true
                    return URLQueryItem(name: item.name, value: redacted)
                }
                return item
            }
        }
        return changed ? (components.string ?? rawURL) : rawURL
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
