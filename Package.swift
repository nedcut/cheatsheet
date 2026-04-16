// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "CheatSheet",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "CheatSheet", targets: ["CheatSheet"])
    ],
    targets: [
        .executableTarget(
            name: "CheatSheet",
            resources: [
                .process("Resources")
            ]
        )
    ]
)
