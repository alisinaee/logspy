# LOGSPY Swift SDK

Remote debugging SDK for native **iOS 15+**, **iPadOS 15+**, and **macOS 13+** apps targeting LOGSPY Wire Protocol v1.

> **Source & issues:** This package is automatically mirrored from [`alisinaee/logspy/sdks/swift`](https://github.com/alisinaee/logspy/tree/main/sdks/swift). Open issues and pull requests in [`alisinaee/logspy`](https://github.com/alisinaee/logspy).

## Swift Package Manager

Add the lightweight mirror repository in Xcode or `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/alisinaee/logspy-swift.git", from: "0.1.0"),
]
```

## Quick start

```swift
import LogSpy

LogSpy.start(config: LogSpyConfig(
    enabled: true,
    server: "192.168.1.20:6752",
    project: "my-ios-app",
    title: "iPhone QA"
))

LogSpy.log("App launched", level: .info, tag: "lifecycle")
```

When `enabled` is `false`, `LogSpy` installs no hooks, opens no sockets, and allocates no buffers.

## Run tests locally

```bash
swift test
```
