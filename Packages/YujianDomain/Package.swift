// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "YujianDomain",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(name: "YujianDomain", targets: ["YujianDomain"]),
    ],
    targets: [
        .target(
            name: "YujianDomain",
            resources: [.process("Resources")]
        ),
        .testTarget(
            name: "YujianDomainTests",
            dependencies: ["YujianDomain"]
        ),
    ]
)
