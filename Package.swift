// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DevMon",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "DevMon",
            path: "Sources/DevMon",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("ServiceManagement"),
            ]
        ),
        .testTarget(name: "DevMonTests", dependencies: ["DevMon"], path: "Tests/DevMonTests"),
    ],
    swiftLanguageModes: [.v5]
)
