// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "LogSpy",
    platforms: [
        .iOS(.v15),
        .macOS(.v13),
    ],
    products: [
        .library(
            name: "LogSpy",
            targets: ["LogSpy"]
        ),
    ],
    targets: [
        .target(
            name: "LogSpy",
            path: "Sources/LogSpy"
        ),
        .testTarget(
            name: "LogSpyTests",
            dependencies: ["LogSpy"],
            path: "Tests/LogSpyTests"
        ),
    ]
)
