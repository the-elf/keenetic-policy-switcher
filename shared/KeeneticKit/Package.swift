// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "KeeneticKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "KeeneticKit", targets: ["KeeneticKit"])],
    targets: [
        // Swift 6 language mode == complete strict concurrency, the same bar
        // ios/project.yml sets via SWIFT_STRICT_CONCURRENCY: complete.
        .target(name: "KeeneticKit", swiftSettings: [.swiftLanguageMode(.v6)]),
        .testTarget(
            name: "KeeneticKitTests",
            dependencies: ["KeeneticKit"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
    ]
)
