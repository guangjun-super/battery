// swift-tools-version: 6.1

import PackageDescription

let package = Package(
    name: "BatteryMenuBar",
    platforms: [
        .macOS(.v13),
    ],
    products: [
        .executable(name: "BatteryApp", targets: ["BatteryApp"]),
    ],
    targets: [
        .executableTarget(
            name: "BatteryApp",
            path: ".",
            exclude: [
                ".build",
                ".github",
                ".swift-cache",
                ".swift-home",
                ".vscode",
                "AGENTS.md",
                "CONTRIBUTING",
                "LICENSE",
                "README.md",
                "app/README.md",
                "app/Tests",
                "update.sh",
            ],
            sources: [
                "app/Sources/BatteryApp",
            ],
            resources: [
                .copy("app/assets"),
                .copy("battery.sh"),
                .copy("setup.sh"),
                .copy("dist"),
            ]
        ),
        .testTarget(
            name: "BatteryAppTests",
            dependencies: ["BatteryApp"],
            path: "app/Tests/BatteryAppTests",
            sources: [
                ".",
            ]
        ),
    ]
)
