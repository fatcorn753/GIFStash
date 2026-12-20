// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "GIFStash",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "GIFStash", path: "Sources/GIFStash"),
        .testTarget(name: "GIFStashTests", dependencies: ["GIFStash"], path: "Tests/GIFStashTests")
    ]
)
