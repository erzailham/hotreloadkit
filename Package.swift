// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "HotReloadKit",
    platforms: [.iOS(.v15), .macOS(.v12)],
    products: [
        .library(name: "HotReloadKit", targets: ["HotReloadKit"])
    ],
    targets: [
        .target(name: "HotReloadKit")
    ]
)
