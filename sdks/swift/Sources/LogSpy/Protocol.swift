import Foundation

public enum LogSpyLevel: String, Sendable, Codable {
    case debug
    case log
    case info
    case warn
    case error
}

public struct LogSpyAtom: Sendable, Codable, Equatable {
    public let id: String
    public let type: String
    public let value: String?
    public let atomId: String?

    public init(id: String, type: String, value: String? = nil, atomId: String? = nil) {
        self.id = id
        self.type = type
        self.value = value
        self.atomId = atomId
    }

    enum CodingKeys: String, CodingKey {
        case id
        case type
        case value
        case atomId = "__atomId"
    }
}

public enum LogSpyProtocol {
    public static func randomId(length: Int = 11) -> String {
        let chars = Array("0123456789abcdefghijklmnopqrstuvwxyz")
        return String((0..<length).map { _ in chars.randomElement() ?? "0" })
    }

    public static func normalizeServer(_ server: String, ssl: Bool?) -> (api: String, secure: Bool) {
        var trimmed = server.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        if trimmed.hasPrefix("https://") {
            return (String(trimmed.dropFirst("https://".count)), ssl ?? true)
        }
        if trimmed.hasPrefix("http://") {
            return (String(trimmed.dropFirst("http://".count)), ssl ?? false)
        }
        return (trimmed, ssl ?? false)
    }

    public static func deviceName(
        os: String,
        osVersion: String = "0",
        version: String = logspySwiftVersion
    ) -> String {
        let cleanOS = os.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cleanVersion = osVersion.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedVersion = cleanVersion.isEmpty ? "0" : cleanVersion
        return "\(cleanOS)/\(resolvedVersion) logspy-swift/\(version)"
    }

    public static func roomCreateURL(config: LogSpyConfig, deviceName: String) -> URL? {
        let (api, secure) = normalizeServer(config.server, ssl: config.ssl)
        let scheme = secure ? "https" : "http"
        guard var components = URLComponents(string: "\(scheme)://\(api)/api/v1/room/create") else {
            return nil
        }
        components.queryItems = [
            URLQueryItem(name: "name", value: deviceName),
            URLQueryItem(name: "group", value: config.project),
            URLQueryItem(name: "title", value: config.title ?? deviceName),
        ]
        return components.url
    }

    public static func roomJoinWebSocketURL(
        config: LogSpyConfig,
        address: String,
        clientId: String
    ) -> URL? {
        let (api, secure) = normalizeServer(config.server, ssl: config.ssl)
        let scheme = secure ? "wss" : "ws"
        guard var components = URLComponents(string: "\(scheme)://\(api)/api/v1/ws/room/join") else {
            return nil
        }
        let secret = config.secret ?? ""
        components.queryItems = [
            URLQueryItem(name: "address", value: address),
            URLQueryItem(name: "name", value: "client:\(clientId)"),
            URLQueryItem(name: "userId", value: "Client"),
            URLQueryItem(name: "forceCreate", value: "true"),
            URLQueryItem(name: "useSecret", value: secret.isEmpty ? "false" : "true"),
            URLQueryItem(name: "secret", value: secret),
        ]
        return components.url
    }

    public static func routeMarker(
        operation: String,
        kind: String,
        name: String,
        address: String,
        timeMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) -> String {
        ["[ROUTE]", operation, kind, name, address, "", String(timeMs)].joined(separator: "\u{001F}")
    }

    public static func currentPlatform() -> (os: String, version: String) {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        let version = "\(v.majorVersion).\(v.minorVersion)"
        #if os(macOS)
        return ("macos", version)
        #elseif os(iOS)
        return ("ios", version)
        #else
        return ("unknown", "0")
        #endif
    }
}
