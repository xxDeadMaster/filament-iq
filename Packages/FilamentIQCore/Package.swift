// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FilamentIQCore",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "FilamentIQCore", targets: ["FilamentIQCore"])
    ],
    targets: [
        .target(name: "FilamentIQCore"),
        .testTarget(name: "FilamentIQCoreTests", dependencies: ["FilamentIQCore"], resources: [.copy("Fixtures")])
    ]
)
