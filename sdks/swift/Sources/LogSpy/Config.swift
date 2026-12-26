import Foundation

public enum LogSpyTracking: String, Sendable {
    case always
    case onDemand
}

public struct LogSpyConfig: Sendable {
    public let enabled: Bool
    public let server: String
    public let project: String
    public let ssl: Bool?
    public let secret: String?
    public let ingestKey: String?
    public let title: String?
    public let tracking: LogSpyTracking
    public let remoteControl: Bool
    public let redactHeaders: Set<String>
    public let redactBodyKeys: Set<String>
    public let redactQueryParams: Set<String>
    /// Kinds of secrets found by their shape in any text.
    public let redactPatterns: Set<LogSpyPattern>
    public let maxBodyBytes: Int

    public init(
        enabled: Bool,
        server: String,
        project: String = "default",
        ssl: Bool? = nil,
        secret: String? = nil,
        ingestKey: String? = nil,
        title: String? = nil,
        tracking: LogSpyTracking = .always,
        remoteControl: Bool = true,
        redactHeaders: Set<String> = LogSpyRedactor.defaultHeaders,
        redactBodyKeys: Set<String> = LogSpyRedactor.defaultKeys,
        redactQueryParams: Set<String> = LogSpyRedactor.defaultKeys,
        redactPatterns: Set<LogSpyPattern> = LogSpyRedactor.defaultPatterns,
        maxBodyBytes: Int = 2 * 1024 * 1024
    ) {
        self.enabled = enabled
        self.server = server
        self.project = project
        self.ssl = ssl
        self.secret = secret
        self.ingestKey = ingestKey
        self.title = title
        self.tracking = tracking
        self.remoteControl = remoteControl
        self.redactHeaders = redactHeaders
        self.redactBodyKeys = redactBodyKeys
        self.redactQueryParams = redactQueryParams
        self.redactPatterns = redactPatterns
        self.maxBodyBytes = maxBodyBytes
    }
}
