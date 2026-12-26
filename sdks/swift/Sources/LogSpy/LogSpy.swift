import Foundation

public final class LogSpy: @unchecked Sendable {
    public static let shared = LogSpy()

    private let lock = NSLock()
    private var config: LogSpyConfig?
    private var scrubber: LogSpyScrubber?
    private var deviceNameValue: String = ""
    private var clientId: String = LogSpyProtocol.randomId()
    private var roomAddress: String?
    private var selfConnection: [String: Any]?
    private var socketTask: URLSessionWebSocketTask?
    private var session: URLSession?
    private var heartbeatWork: DispatchWorkItem?
    private var retryWork: DispatchWorkItem?
    private var retryDelay: TimeInterval = 2.0
    private var stopped = true
    private var paused = false
    private var user: String?
    private var traits: [String: String] = [:]
    private var history = LogSpyRingBuffer<String>(maxItems: 5000)
    private let queue = DispatchQueue(label: "dev.logspy.swift.transport")

    private init() {}

    public static var isEnabled: Bool {
        shared.isEnabled
    }

    public static var deviceName: String {
        shared.deviceName
    }

    public static var historyCount: Int {
        shared.historyCount
    }

    public static func start(config: LogSpyConfig) {
        shared.start(config: config)
    }

    public static func stop() {
        shared.stop()
    }

    public static func pause() {
        shared.pause()
    }

    public static func resume() {
        shared.resume()
    }

    public static func identify(_ user: String, traits: [String: String] = [:]) {
        shared.identify(user, traits: traits)
    }

    public static func log(_ message: String, level: LogSpyLevel = .log, tag: String? = nil, route: String = "") {
        shared.log(message, level: level, tag: tag, route: route)
    }

    public static func route(operation: String, kind: String = "page", name: String, address: String) {
        shared.route(operation: operation, kind: kind, name: name, address: address)
    }

    /// Records an HTTP network call summary in LOGSPY (used by `LogSpyURLProtocol`
    /// or custom `URLSession` wrappers).
    public static func recordNetwork(
        method: String,
        url: String,
        status: Int,
        durationMs: Int,
        requestHeaders: [String: String] = [:],
        error: String? = nil
    ) {
        shared.recordNetwork(
            method: method,
            url: url,
            status: status,
            durationMs: durationMs,
            requestHeaders: requestHeaders,
            error: error
        )
    }

    /// Fetches remote settings (`GET /api/v1/settings?project=...`) asynchronously.
    public static func refreshRemoteSettings() {
        shared.refreshRemoteSettings()
    }

    public var isEnabled: Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let config else { return false }
        return config.enabled && !config.server.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public var deviceName: String {
        lock.lock()
        defer { lock.unlock() }
        return deviceNameValue
    }

    public var historyCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return history.count
    }

    public func start(config: LogSpyConfig) {
        lock.lock()
        guard config.enabled, !config.server.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            self.config = nil
            self.scrubber = nil
            self.stopped = true
            lock.unlock()
            return
        }
        let platform = LogSpyProtocol.currentPlatform()
        self.config = config
        self.scrubber = LogSpyScrubber(config: config)
        self.deviceNameValue = LogSpyProtocol.deviceName(os: platform.os, osVersion: platform.version)
        self.stopped = false
        self.paused = config.tracking == .onDemand
        self.retryDelay = 2.0
        lock.unlock()

        queue.async { [weak self] in
            self?.refreshRemoteSettings()
            self?.connect()
        }
    }

    public func recordNetwork(
        method: String,
        url: String,
        status: Int,
        durationMs: Int,
        requestHeaders: [String: String] = [:],
        error: String? = nil
    ) {
        lock.lock()
        guard let cfg = self.config else {
            lock.unlock()
            return
        }
        lock.unlock()
        let safeUrl = LogSpyRedactor.redactURL(url, blocked: cfg.redactQueryParams)
        let note = error.map { " — \($0)" } ?? ""
        log("\(method.uppercased()) \(status) \(safeUrl) (\(durationMs)ms)\(note)",
            level: (status == 0 || status >= 400 || error != nil) ? .error : .info,
            tag: "network")
    }

    public func refreshRemoteSettings() {
        lock.lock()
        guard let cfg = self.config, cfg.enabled else {
            lock.unlock()
            return
        }
        lock.unlock()
        let trimmed = cfg.server.replacingOccurrences(of: #"^https?://"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let scheme = (cfg.ssl == true) ? "https" : "http"
        let project = cfg.project.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "default"
        guard let url = URL(string: "\(scheme)://\(trimmed)/api/v1/settings?project=\(project)") else { return }
        var req = URLRequest(url: url)
        req.timeoutInterval = 8
        if let key = cfg.ingestKey, !key.isEmpty {
            req.setValue(key, forHTTPHeaderField: "X-LogSpy-Key")
        }
        URLSession.shared.dataTask(with: req) { [weak self] data, response, _ in
            guard let self,
                  let http = response as? HTTPURLResponse,
                  http.statusCode == 200,
                  let data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let payload = json["data"] as? [String: Any],
                  let settings = payload["settings"] as? [String: Any],
                  let privacy = settings["privacy"] as? [String: Any] else { return }
            let extraHeaders = (privacy["headers"] as? [String]) ?? []
            let extraKeys = (privacy["keys"] as? [String]) ?? []
            if extraHeaders.isEmpty && extraKeys.isEmpty { return }
            self.lock.lock()
            if let current = self.config {
                let merged = LogSpyConfig(
                    enabled: current.enabled,
                    server: current.server,
                    project: current.project,
                    ssl: current.ssl,
                    secret: current.secret,
                    ingestKey: current.ingestKey,
                    title: current.title,
                    tracking: current.tracking,
                    remoteControl: current.remoteControl,
                    redactHeaders: current.redactHeaders.union(extraHeaders),
                    redactBodyKeys: current.redactBodyKeys.union(extraKeys),
                    redactQueryParams: current.redactQueryParams.union(extraKeys),
                    redactPatterns: current.redactPatterns,
                    maxBodyBytes: current.maxBodyBytes
                )
                self.config = merged
                self.scrubber = LogSpyScrubber(config: merged)
            }
            self.lock.unlock()
        }.resume()
    }

    public func stop() {
        lock.lock()
        stopped = true
        heartbeatWork?.cancel()
        heartbeatWork = nil
        retryWork?.cancel()
        retryWork = nil
        let task = socketTask
        socketTask = nil
        lock.unlock()

        task?.cancel(with: .normalClosure, reason: nil)
    }

    public func pause() {
        lock.lock()
        paused = true
        lock.unlock()
    }

    public func resume() {
        lock.lock()
        paused = false
        lock.unlock()
    }

    public func identify(_ user: String, traits: [String: String] = [:]) {
        lock.lock()
        self.user = user
        self.traits = traits
        let shouldSend = !stopped && socketTask != nil
        lock.unlock()
        if shouldSend {
            sendRoomInfo()
        }
    }

    public func log(_ message: String, level: LogSpyLevel = .log, tag: String? = nil, route: String = "") {
        guard let scrubber = activeScrubber else { return }
        record(
            scrubber.text(tag.map { "[\($0)] \(message)" } ?? message),
            level: level,
            route: scrubber.text(route)
        )
    }

    // Nil while nothing is recorded.
    private var activeScrubber: LogSpyScrubber? {
        lock.lock()
        defer { lock.unlock() }
        guard let config, config.enabled, !paused else { return nil }
        return scrubber
    }

    // `text` and `route` have no secrets left.
    private func record(_ text: String, level: LogSpyLevel, route: String) {
        lock.lock()
        guard let config, config.enabled, !paused else {
            lock.unlock()
            return
        }
        let msgId = LogSpyProtocol.randomId()
        let payload: [String: Any] = [
            "role": "client",
            "type": "console",
            "data": [
                "id": msgId,
                "logType": level.rawValue,
                "logs": [
                    ["id": LogSpyProtocol.randomId(), "type": "string", "value": text],
                ],
                "time": Int64(Date().timeIntervalSince1970 * 1000),
                "url": route,
            ],
        ]
        guard let messageJSON = Self.jsonString(payload) else {
            lock.unlock()
            return
        }
        history.append(id: msgId, item: messageJSON)
        let task = socketTask
        lock.unlock()

        if let task {
            Self.sendEnvelope(task: task, frame: ["type": "broadcast", "content": ["data": payload]])
        }
    }

    public func route(operation: String, kind: String = "page", name: String, address: String) {
        guard let scrubber = activeScrubber else { return }
        // Each part on its own: read as one text, a secret at the end of the
        // address would take the separators after it along.
        let safeAddress = scrubber.text(address)
        let marker = LogSpyProtocol.routeMarker(
            operation: operation, kind: kind, name: scrubber.text(name), address: safeAddress
        )
        record(marker, level: .debug, route: safeAddress)
    }

    private func connect() {
        lock.lock()
        guard !stopped, let config, config.enabled else {
            lock.unlock()
            return
        }
        let name = deviceNameValue
        let existingRoom = roomAddress
        let cId = clientId
        lock.unlock()

        let urlSession = session ?? URLSession(configuration: .default)
        lock.lock()
        session = urlSession
        lock.unlock()

        if let existingRoom {
            openSocket(session: urlSession, config: config, address: existingRoom, clientId: cId)
            return
        }

        guard let createURL = LogSpyProtocol.roomCreateURL(config: config, deviceName: name) else {
            scheduleReconnect(resetRoom: true)
            return
        }
        var request = URLRequest(url: createURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let secret = config.secret ?? ""
        request.httpBody = try? JSONSerialization.data(withJSONObject: [
            "useSecret": !secret.isEmpty,
            "secret": secret,
        ])

        urlSession.dataTask(with: request) { [weak self] data, _, error in
            guard let self else { return }
            guard error == nil,
                  let data,
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let payload = obj["data"] as? [String: Any],
                  let address = payload["address"] as? String,
                  !address.isEmpty else {
                self.scheduleReconnect(resetRoom: true)
                return
            }
            self.lock.lock()
            self.roomAddress = address
            self.lock.unlock()
            self.openSocket(session: urlSession, config: config, address: address, clientId: cId)
        }.resume()
    }

    private func openSocket(session: URLSession, config: LogSpyConfig, address: String, clientId: String) {
        guard let wsURL = LogSpyProtocol.roomJoinWebSocketURL(config: config, address: address, clientId: clientId) else {
            scheduleReconnect(resetRoom: false)
            return
        }
        let task = session.webSocketTask(with: wsURL)
        lock.lock()
        guard !stopped else {
            lock.unlock()
            return
        }
        socketTask = task
        retryDelay = 2.0
        lock.unlock()

        task.resume()
        scheduleHeartbeat()
        receiveLoop(task: task)
    }

    private func receiveLoop(task: URLSessionWebSocketTask) {
        task.receive { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let message):
                self.scheduleHeartbeat()
                if case .string(let text) = message {
                    self.handleFrame(text, task: task)
                }
                self.receiveLoop(task: task)
            case .failure:
                self.scheduleReconnect(resetRoom: false)
            }
        }
    }

    private func handleFrame(_ raw: String, task: URLSessionWebSocketTask) {
        guard let data = raw.data(using: .utf8),
              let frame = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = frame["type"] as? String else {
            return
        }
        let content = frame["content"] as? [String: Any] ?? [:]
        switch type {
        case "connect":
            lock.lock()
            selfConnection = content["selfConnection"] as? [String: Any]
            let conns = content["roomConnections"] as? [[String: Any]] ?? []
            let hasDebugger = conns.contains { ($0["userId"] as? String) == "Debugger" }
            lock.unlock()
            sendRoomInfo()
            if hasDebugger {
                sendClientInfo(task: task)
            }
        case "join":
            if let conn = content["connection"] as? [String: Any],
               (conn["userId"] as? String) == "Debugger" {
                sendClientInfo(task: task)
            }
        case "message":
            guard let from = content["from"] as? [String: Any],
                  let msg = content["data"] as? [String: Any],
                  let msgType = msg["type"] as? String else {
                return
            }
            if msgType == "debugger-online" {
                let latestId = (msg["data"] as? [String: Any])?["latestId"] as? String
                flushHistory(to: from, latestId: latestId, task: task)
            }
        case "close", "error":
            scheduleReconnect(resetRoom: false)
        default:
            break
        }
    }

    private func sendRoomInfo() {
        guard let frame = roomInfoFrame() else { return }
        lock.lock()
        let task = socketTask
        lock.unlock()
        if let task { Self.sendEnvelope(task: task, frame: frame) }
    }

    func roomInfoFrame() -> [String: Any]? {
        lock.lock()
        defer { lock.unlock() }
        guard let config else { return nil }
        var tags: [String: String] = [
            "title": config.title ?? deviceNameValue,
            "name": deviceNameValue,
            "group": config.project,
        ]
        if config.remoteControl {
            tags["tracking"] = paused ? "off" : "on"
        }
        if let user, !user.isEmpty, let scrubber {
            tags["user"] = scrubber.text(user)
        }
        if !traits.isEmpty, let scrubber, let traitsJSON = Self.jsonString(scrubber.fields(traits)) {
            tags["traits"] = traitsJSON
        }
        return [
            "type": "updateRoomInfo",
            "content": [
                "info": [
                    "name": deviceNameValue,
                    "group": config.project,
                    "tags": tags,
                ],
            ],
        ]
    }

    /// The messages kept for a debugger that joins later.
    var historyItems: [String] {
        lock.lock()
        defer { lock.unlock() }
        return history.since(latestId: nil)
    }

    private func sendClientInfo(task: URLSessionWebSocketTask) {
        lock.lock()
        let ua = deviceNameValue
        lock.unlock()
        let payload: [String: Any] = [
            "role": "client",
            "type": "client-info",
            "data": [
                "sdk": "logspy-swift",
                "isDevTools": false,
                "ua": ua,
                "plugins": ["ConsolePlugin", "NetworkPlugin", "SystemPlugin", "StoragePlugin"],
            ],
        ]
        Self.sendEnvelope(task: task, frame: ["type": "broadcast", "content": ["data": payload]])
    }

    private func flushHistory(to debugger: [String: Any], latestId: String?, task: URLSessionWebSocketTask) {
        lock.lock()
        guard let selfConn = selfConnection else {
            lock.unlock()
            return
        }
        let items = history.since(latestId: latestId)
        lock.unlock()

        for raw in items {
            guard let data = raw.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                continue
            }
            Self.sendEnvelope(task: task, frame: [
                "type": "message",
                "content": [
                    "data": obj,
                    "from": selfConn,
                    "to": debugger,
                ],
            ])
        }
    }

    private func scheduleHeartbeat() {
        lock.lock()
        heartbeatWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let task = self.socketTask
            let isStopped = self.stopped
            self.lock.unlock()
            guard !isStopped, let task else { return }
            Self.sendEnvelope(task: task, frame: ["type": "ping", "content": NSNull()])
            self.scheduleHeartbeat()
        }
        heartbeatWork = work
        lock.unlock()
        queue.asyncAfter(deadline: .now() + 5.0, execute: work)
    }

    private func scheduleReconnect(resetRoom: Bool) {
        lock.lock()
        heartbeatWork?.cancel()
        heartbeatWork = nil
        retryWork?.cancel()
        let oldTask = socketTask
        socketTask = nil
        if resetRoom {
            roomAddress = nil
        }
        guard !stopped else {
            lock.unlock()
            oldTask?.cancel(with: .goingAway, reason: nil)
            return
        }
        let delay = retryDelay
        retryDelay = min(retryDelay * 1.5, 30.0)
        let work = DispatchWorkItem { [weak self] in
            self?.connect()
        }
        retryWork = work
        lock.unlock()

        oldTask?.cancel(with: .goingAway, reason: nil)
        queue.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private static func sendEnvelope(task: URLSessionWebSocketTask, frame: [String: Any]) {
        guard let text = jsonString(frame) else { return }
        task.send(.string(text)) { _ in }
    }

    private static func jsonString(_ object: Any) -> String? {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }
}
