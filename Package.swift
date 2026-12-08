// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "HotReloadKit",
    platforms: [.iOS(.v15), .macOS(.v12)],
    products: [
        .library(name: "HotReloadKit", targets: ["HotReloadKit"]),
        .plugin(name: "EnableHotReload", targets: ["EnableHotReload"])
    ],
    targets: [
        .target(name: "HotReloadKit"),
        .testTarget(
            name: "HotReloadKitTests",
            dependencies: ["HotReloadKit"]
        ),
        .plugin(
            name: "EnableHotReload",
            capability: .command(
                intent: .custom(
                    verb: "enable-hot-reload",
                    description: "Enable Hot Reload"
                ),
                permissions: [
                    .writeToPackageDirectory(reason: "Configure the selected Debug app target and install its build support files."),
                    .allowNetworkConnections(
                        scope: .all(ports: [443]),
                        reason: "Download the Xcodeproj setup dependency into the plugin's cache."
                    )
                ]
            )
        )
    ]
)
