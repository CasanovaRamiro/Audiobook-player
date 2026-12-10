// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AudiobookCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "AudiobookCore", targets: ["AudiobookCore"])],
    targets: [
        .target(name: "AudiobookCore"),
        .testTarget(name: "AudiobookCoreTests", dependencies: ["AudiobookCore"]),
    ],
    swiftLanguageModes: [.v6]
)
