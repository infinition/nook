// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Nook",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "NookCore", targets: ["NookCore"]),
        .executable(name: "Nook", targets: ["Nook"])
    ],
    targets: [
        .target(
            name: "NookCore",
            path: "Sources/NookCore",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Security"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .executableTarget(
            name: "Nook",
            dependencies: ["NookCore"],
            path: "Sources/NookApp"
        ),
        .testTarget(
            name: "NookTests",
            dependencies: ["NookCore"],
            path: "Tests/NookTests"
        )
    ]
)
