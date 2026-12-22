// swift-tools-version:6.4
import PackageDescription

let package = Package(
    name: "Chime",
    platforms: [.macOS(.v27)],
    targets: [
        .executableTarget(
            name: "Chime",
            path: "Sources/Chime"
        ),
        .testTarget(
            name: "ChimeTests",
            dependencies: ["Chime"],
            path: "Tests/ChimeTests"
        ),
    ]
)
