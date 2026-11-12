// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Buoy",
    platforms: [.macOS(.v15)],
    targets: [
        // Everything that is not UI: models, disk store, forms, prompts, LLM client.
        .target(name: "BuoyCore"),
        .executableTarget(name: "Buoy", dependencies: ["BuoyCore"]),
        // Headless driver for live end-to-end checks against the real model.
        .executableTarget(name: "buoy-cli", dependencies: ["BuoyCore"], path: "Sources/buoy-cli"),
        .testTarget(name: "BuoyCoreTests", dependencies: ["BuoyCore"]),
    ]
)
