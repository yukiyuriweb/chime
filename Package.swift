// swift-tools-version:6.2
import PackageDescription

let package = Package(
    name: "Chime",
    platforms: [.macOS(.v26)],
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
