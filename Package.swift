// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Knob",
    platforms: [.macOS(.v14)],
    targets: [
        // Declarations for the private IOAVService I2C functions in IOKit.
        .target(name: "CIOAV", path: "Sources/CIOAV"),
        .executableTarget(
            name: "Knob",
            dependencies: ["CIOAV"],
            path: "Sources/Knob",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("AppKit"),
                .linkedFramework("ServiceManagement"),
            ]
        ),
    ]
)
