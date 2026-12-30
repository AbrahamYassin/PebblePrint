// swift-tools-version:5.10
import PackageDescription
let package = Package(
    name: "NFCCardStudio",
    platforms: [.macOS(.v14)],
    targets: [
        .systemLibrary(name: "CCups"),
        .target(name: "StudioCore", dependencies: ["CCups"], linkerSettings: [.linkedLibrary("sqlite3"), .linkedFramework("IOKit")]),
        .executableTarget(name: "NFCCardStudio", dependencies: ["StudioCore", "BrandUI"]),
        .target(name: "BrandUI", dependencies: ["StudioCore"]),
        .executableTarget(name: "PebbleInstaller", dependencies: ["StudioCore", "BrandUI"]),
        .executableTarget(name: "StudioCheck", dependencies: ["StudioCore", "CCups"]),
    ]
)
