// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "CloudnKit",
    defaultLocalization: "zh-Hans",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "CloudnKit", targets: ["CloudnKit"])
    ],
    targets: [
        .target(name: "CloudnKit"),
        .testTarget(name: "CloudnKitTests", dependencies: ["CloudnKit"])
    ]
)
