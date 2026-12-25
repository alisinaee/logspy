import XCTest
@testable import LogSpy

final class LogSpyTests: XCTestCase {
    func testDeviceNameFormatting() {
        XCTAssertEqual(
            LogSpyProtocol.deviceName(os: "ios", osVersion: "18.0"),
            "ios/18.0 logspy-swift/\(logspySwiftVersion)"
        )
        XCTAssertEqual(
            LogSpyProtocol.deviceName(os: "ipados", osVersion: "18.0"),
            "ipados/18.0 logspy-swift/\(logspySwiftVersion)"
        )
        XCTAssertEqual(
            LogSpyProtocol.deviceName(os: "macos", osVersion: "15.0"),
            "macos/15.0 logspy-swift/\(logspySwiftVersion)"
        )
    }

    func testRoomAndWebSocketURLs() {
        let config = LogSpyConfig(
            enabled: true,
            server: "https://dbg.example.com/logspy",
            project: "ios-shop",
            secret: "topsecret",
            title: "iPhone QA"
        )
        let createURL = LogSpyProtocol.roomCreateURL(config: config, deviceName: "ios/18.0 logspy-swift/\(logspySwiftVersion)")
        XCTAssertNotNil(createURL)
        XCTAssertEqual(createURL?.scheme, "https")
        XCTAssertTrue(createURL?.absoluteString.contains("/logspy/api/v1/room/create") == true)
        XCTAssertTrue(createURL?.absoluteString.contains("group=ios-shop") == true)

        let wsURL = LogSpyProtocol.roomJoinWebSocketURL(config: config, address: "room-42", clientId: "abc123def45")
        XCTAssertNotNil(wsURL)
        XCTAssertEqual(wsURL?.scheme, "wss")
        XCTAssertTrue(wsURL?.absoluteString.contains("address=room-42") == true)
        XCTAssertTrue(wsURL?.absoluteString.contains("forceCreate=true") == true)
        XCTAssertTrue(wsURL?.absoluteString.contains("useSecret=true") == true)
    }

    func testRedaction() {
        let headers = LogSpyRedactor.redactHeaders([
            ("Authorization", "Bearer live"),
            ("X-Api-Key", "secret"),
            ("Accept", "application/json"),
        ])
        XCTAssertEqual(headers[0].1, LogSpyRedactor.redacted)
        XCTAssertEqual(headers[1].1, LogSpyRedactor.redacted)
        XCTAssertEqual(headers[2].1, "application/json")

        let url = LogSpyRedactor.redactURL("https://user:pw@example.com/auth?access_token=abc&page=2")
        XCTAssertFalse(url.contains(":pw@"))
        XCTAssertFalse(url.contains("access_token=abc"))
        XCTAssertTrue(url.contains("page=2"))

        let input: [String: Any] = [
            "user": "ali",
            "accessToken": "jwt-123",
            "nested": [
                "password": "pw",
                "items": [["otp": "9999", "ok": true]],
            ],
        ]
        let output = LogSpyRedactor.redactJSONObject(input) as? [String: Any]
        XCTAssertEqual(output?["user"] as? String, "ali")
        XCTAssertEqual(output?["accessToken"] as? String, LogSpyRedactor.redacted)
        let nested = output?["nested"] as? [String: Any]
        XCTAssertEqual(nested?["password"] as? String, LogSpyRedactor.redacted)
        let items = nested?["items"] as? [[String: Any]]
        XCTAssertEqual(items?.first?["otp"] as? String, LogSpyRedactor.redacted)
        XCTAssertEqual(items?.first?["ok"] as? Bool, true)
    }

    func testRingBufferReplayAndBound() {
        var buffer = LogSpyRingBuffer<String>(maxItems: 3)
        buffer.append(id: "m1", item: "one")
        buffer.append(id: "m2", item: "two")
        buffer.append(id: "m3", item: "three")
        buffer.append(id: "m4", item: "four")

        XCTAssertEqual(buffer.count, 3)
        XCTAssertEqual(buffer.since(latestId: "m2"), ["three", "four"])
        XCTAssertEqual(buffer.since(latestId: "unknown"), ["two", "three", "four"])
        XCTAssertEqual(buffer.since(latestId: "m4"), [])
    }

    func testRouteMarkerUsesUnitSeparator() {
        let marker = LogSpyProtocol.routeMarker(
            operation: "push",
            kind: "page",
            name: "checkout",
            address: "/checkout",
            timeMs: 123456
        )
        XCTAssertEqual(marker, "[ROUTE]\u{001F}push\u{001F}page\u{001F}checkout\u{001F}/checkout\u{001F}\u{001F}123456")
    }

    func testDisabledFacadeIsSafeNoOp() {
        LogSpy.start(config: LogSpyConfig(enabled: false, server: "127.0.0.1:6752"))
        XCTAssertFalse(LogSpy.isEnabled)
        let before = LogSpy.historyCount
        LogSpy.log("should not buffer", level: .info)
        LogSpy.route(operation: "push", name: "home", address: "/")
        XCTAssertEqual(LogSpy.historyCount, before)
        LogSpy.stop()
    }

    // The cases every LOGSPY SDK shares. The mirror repository has no copy.
    func testSharedPatternCases() throws {
        let file = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("../../../../packages/logspy/test/format/vectors.json")
            .standardizedFileURL
        guard FileManager.default.fileExists(atPath: file.path) else {
            throw XCTSkip("No shared cases here")
        }
        let cases = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [[String: Any]]
        )
        XCTAssertGreaterThan(cases.count, 20)
        let names = Set(LogSpyRedactor.defaultKeys.union(LogSpyRedactor.defaultHeaders)
            .map(LogSpyRedactor.normalizeKey))
        for item in cases {
            let text = try XCTUnwrap(item["in"] as? String)
            let expected = try XCTUnwrap(item["out"] as? String)
            let extra = try (item["enable"] as? [String] ?? []).map {
                try XCTUnwrap(LogSpyPattern(rawValue: $0))
            }
            let patterns = LogSpyRedactor.defaultPatterns.union(extra)
            let out = SecretPatterns.apply(text, patterns: patterns, names: names)
            XCTAssertEqual(out, expected, text)
            XCTAssertEqual(SecretPatterns.apply(out, patterns: patterns, names: names), expected, text)
        }
    }

    func testURLsRelativeFragmentsAndPasswords() {
        let cases = [
            "/login?token=hunter2&page=2": "/login?token=%3Credacted%3E&page=2",
            "https://a.test/x?accessToken=s1&page=2#idToken=s2":
                "https://a.test/x?accessToken=%3Credacted%3E&page=2#idToken=%3Credacted%3E",
            "https://bob:p@hunter2@a.test/x": "https://bob:%3Credacted%3E@a.test/x",
            "https://a.test/p?q=a%20b&page=2": "https://a.test/p?q=a%20b&page=2",
        ]
        for (url, expected) in cases {
            XCTAssertEqual(LogSpyRedactor.redactURL(url), expected)
        }
    }

    func testNoSecretIsKeptOrSent() throws {
        // Port 1 is closed, so nothing connects.
        LogSpy.start(config: LogSpyConfig(enabled: true, server: "127.0.0.1:1"))
        defer { LogSpy.stop() }
        let before = LogSpy.historyCount
        LogSpy.identify("sara", traits: ["plan": "pro", "accessToken": "hunter2", "note": "pin=hunter2"])
        LogSpy.log("password=hunter2 done", route: "/reset?token=hunter2")
        LogSpy.log("Authorization: Bearer hunter2.123456", tag: "http")
        LogSpy.log(#"{"user":"sara","password":"hunter2","otp":["hunter2"]}"#)
        LogSpy.log("failed: https://svc:hunter2@pay.test/x?access_token=hunter2, errno 1", level: .error)
        LogSpy.route(operation: "push", name: "reset", address: "/reset?token=hunter2")

        let kept = LogSpy.shared.historyItems.suffix(LogSpy.historyCount - before)
        XCTAssertEqual(kept.count, 5)
        let info = try JSONSerialization.data(withJSONObject: XCTUnwrap(LogSpy.shared.roomInfoFrame()))
        let all = kept.joined(separator: "\n") + String(decoding: info, as: UTF8.self)
        XCTAssertFalse(all.contains("hunter2"), all)
        for word in ["sara", "pro", "done", "http", "errno 1", "reset"] {
            XCTAssertTrue(all.contains(word), word)
        }

        // The panel splits the marker at U+001F.
        let last = try XCTUnwrap(kept.last?.data(using: .utf8))
        let message = try JSONSerialization.jsonObject(with: last) as? [String: Any]
        let logs = (message?["data"] as? [String: Any])?["logs"] as? [[String: Any]]
        let parts = (logs?.first?["value"] as? String)?.components(separatedBy: "\u{001F}")
        XCTAssertEqual(parts?.count, 7)
        XCTAssertEqual(parts?[4], "/reset?token=<redacted>")
    }

    func testAppChoosesItsOwnNamesAndPatterns() {
        let own = LogSpyScrubber(config: LogSpyConfig(
            enabled: true, server: "x", redactBodyKeys: ["loyalty"], redactQueryParams: [],
            redactPatterns: [.namedValue, .phone]
        ))
        XCTAssertEqual(own.text("loyalty=x token=y 09123456789"), "loyalty=<redacted> token=y <redacted>")
    }

    func testLongTextIsReadQuickly() {
        let scrubber = LogSpyScrubber(config: LogSpyConfig(enabled: true, server: "x"))
        let text = String(repeating: "row 12: name=value, ", count: 50_000) + "token=hunter2"
        let start = Date()
        XCTAssertFalse(scrubber.text(text).contains("hunter2"))
        XCTAssertLessThan(Date().timeIntervalSince(start), 10)
    }
}
