// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "PunchlineKit",
    platforms: [
        .iOS(.v26),
        .macOS(.v26)
    ],
    products: [
        .library(
            name: "PunchlineKit",
            targets: ["PunchlineKit"]
        )
    ],
    targets: [
        .target(
            name: "PunchlineKit",
            resources: [
                .process("Resources")
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .testTarget(
            name: "PunchlineKitTests",
            dependencies: ["PunchlineKit"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        )
    ]
)
