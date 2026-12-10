// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "DisplayVolume",
    platforms: [.macOS(.v14)],
    targets: [
        // Declarations for the private IOAVService I2C functions in IOKit.
        .target(name: "CIOAV", path: "Sources/CIOAV"),
        .executableTarget(
            name: "DisplayVolume",
            dependencies: ["CIOAV"],
            path: "Sources/DisplayVolume",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("AppKit"),
                .linkedFramework("ServiceManagement"),
            ]
        ),
    ]
)
