// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EvolisPebbleMacOS",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "PebbleProtocol", targets: ["PebbleProtocol"]),
        .executable(name: "pebble-cli", targets: ["pebble-cli"]),
    ],
    targets: [
        .target(name: "PebbleProtocol"),
        .executableTarget(name: "pebble-cli", dependencies: ["PebbleProtocol"]),
        .testTarget(name: "PebbleProtocolTests", dependencies: ["PebbleProtocol"]),
    ]
)
