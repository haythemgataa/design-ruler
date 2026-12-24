// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "GraticuleCore",
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "GraticuleCore", targets: ["GraticuleCore"]),
    ],
    targets: [
        .target(name: "GraticuleCore"),
        .testTarget(
            name: "GraticuleCoreTests",
            dependencies: ["GraticuleCore"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
