// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "HasiShot",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "HasiShotCore", path: "Sources/HasiShotCore"),
        .executableTarget(name: "HasiShot", dependencies: ["HasiShotCore"], path: "Sources/HasiShot"),
        .testTarget(name: "HasiShotCoreTests", dependencies: ["HasiShotCore"], path: "Tests/HasiShotCoreTests"),
    ]
)
