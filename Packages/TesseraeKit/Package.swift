// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "TesseraeKit",
    platforms: [
        .iOS(.v18),
        .macOS(.v14),
    ],
    products: [
        .library(name: "TesseraeKit", targets: ["TesseraeKit"]),
    ],
    targets: [
        .target(name: "CChroma16", linkerSettings: [.linkedFramework("Accelerate")]),
        .target(
            name: "TesseraeKit",
            dependencies: ["CChroma16"],
            resources: [.copy("ThirdPartyNotices/Chroma16.txt")]
        ),
        .testTarget(
            name: "TesseraeKitTests",
            dependencies: ["TesseraeKit"]
        ),
    ]
)
