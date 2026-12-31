// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "JachtseizoenKit",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "JachtseizoenCore",
            targets: ["JachtseizoenCore"]
        ),
        .library(
            name: "JachtseizoenNetwork",
            targets: ["JachtseizoenNetwork"]
        ),
        .library(
            name: "JachtseizoenUI",
            targets: ["JachtseizoenUI"]
        ),
        .executable(
            name: "JachtseizoenMacPreview",
            targets: ["JachtseizoenMacPreview"]
        ),
        .executable(
            name: "JachtseizoenTestRunner",
            targets: ["JachtseizoenTestRunner"]
        )
    ],
    targets: [
        .target(
            name: "JachtseizoenCore",
            path: "Sources/JachtseizoenCore"
        ),
        .target(
            name: "JachtseizoenNetwork",
            dependencies: ["JachtseizoenCore"],
            path: "Sources/JachtseizoenNetwork"
        ),
        .target(
            name: "JachtseizoenUI",
            dependencies: ["JachtseizoenCore", "JachtseizoenNetwork"],
            path: "Sources/JachtseizoenUI"
        ),
        .executableTarget(
            name: "JachtseizoenMacPreview",
            dependencies: ["JachtseizoenUI", "JachtseizoenCore", "JachtseizoenNetwork"],
            path: "Sources/JachtseizoenMacPreview"
        ),
        .executableTarget(
            name: "JachtseizoenTestRunner",
            dependencies: ["JachtseizoenCore", "JachtseizoenNetwork"],
            path: "Sources/JachtseizoenTestRunner"
        ),
        .testTarget(
            name: "JachtseizoenCoreTests",
            dependencies: ["JachtseizoenCore"],
            path: "Tests/JachtseizoenCoreTests"
        ),
        .testTarget(
            name: "JachtseizoenNetworkTests",
            dependencies: ["JachtseizoenNetwork", "JachtseizoenCore"],
            path: "Tests/JachtseizoenNetworkTests"
        )
    ]
)
