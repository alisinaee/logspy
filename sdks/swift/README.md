# LOGSPY Swift SDK

Remote debugging SDK for native **iOS 15+**, **iPadOS 15+**, and **macOS 13+** apps targeting LOGSPY Wire Protocol v1.

> **Source & issues:** This package is automatically mirrored from [`alisinaee/logspy/sdks/swift`](https://github.com/alisinaee/logspy/tree/main/sdks/swift). Open issues and pull requests in [`alisinaee/logspy`](https://github.com/alisinaee/logspy).

## Swift Package Manager

The `logspy-swift` mirror has no release yet. For now, clone this repository and add `sdks/swift` as a local package in Xcode or `Package.swift`:

```swift
dependencies: [
    .package(path: "../logspy/sdks/swift"),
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

## What is hidden

Secrets are replaced by `<redacted>` on the device, before anything is kept or sent: in log lines, routes, the user and traits. The names (`redactHeaders`, `redactBodyKeys`, `redactQueryParams`) and text patterns (`redactPatterns`) are the same as in the Flutter package. `.phone` and `.iranNationalId` are off by default:

```swift
redactPatterns: LogSpyRedactor.defaultPatterns.union([.phone])
```

A set you pass replaces the default one. No rule finds every secret, so do not log what must stay private. At start, this SDK reads the extra header and key names from the panel. It does not apply the other panel settings yet.

## Network

Add `LogSpyURLProtocol` to the configuration of a `URLSession`:

```swift
let configuration = URLSessionConfiguration.default
configuration.protocolClasses = [LogSpyURLProtocol.self]
let session = URLSession(configuration: configuration)
```

It records the method, status, URL and time of each request as a console line. Only sessions whose configuration lists it are recorded. It does not record headers or bodies, and the requests do not show in the Network tab.

## Run tests locally

```bash
swift test
```
