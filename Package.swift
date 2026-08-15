// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "GameBridge",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "GameBridge",
            path: "Sources/GameBridge",
            resources: [
                .copy("Resources")
            ]
        )
    ]
)