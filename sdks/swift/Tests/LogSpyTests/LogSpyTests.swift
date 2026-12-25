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
}
