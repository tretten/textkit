// swift-tools-version:6.2
import PackageDescription

let package = Package(
    name: "TextKit",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "TextKit",
            path: "Sources/TextKit",
            swiftSettings: [.unsafeFlags(["-swift-version", "5"])],
            linkerSettings: [.linkedFramework("IOKit")]
        )
    ]
)
