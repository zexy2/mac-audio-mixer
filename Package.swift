// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MacMixer",
    platforms: [
        .macOS("14.2")
    ],
    products: [
        .library(name: "AudioMixerCore", targets: ["AudioMixerCore"]),
        .library(name: "AudioMixerEngine", targets: ["AudioMixerEngine"]),
        .executable(name: "MacMixer", targets: ["MacMixer"]),
        .executable(name: "MacMixerProbe", targets: ["MacMixerProbe"])
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-atomics.git", from: "1.2.0")
    ],
    targets: [
        .target(name: "AudioMixerCore"),
        .target(
            name: "AudioMixerEngine",
            dependencies: [
                "AudioMixerCore",
                .product(name: "Atomics", package: "swift-atomics")
            ],
            linkerSettings: [
                .linkedFramework("CoreAudio"),
                .linkedFramework("AppKit")
            ]
        ),
        .executableTarget(
            name: "MacMixer",
            dependencies: ["AudioMixerCore", "AudioMixerEngine"],
            path: "Sources/MacMixerApp",
            linkerSettings: [
                .linkedFramework("SwiftUI"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("AppKit")
            ]
        ),
        .executableTarget(
            name: "MacMixerProbe",
            dependencies: ["AudioMixerCore", "AudioMixerEngine"],
            path: "Sources/MacMixerProbe",
            linkerSettings: [
                .linkedFramework("CoreAudio"),
                .linkedFramework("AppKit")
            ]
        ),
        .testTarget(
            name: "AudioMixerCoreTests",
            dependencies: ["AudioMixerCore"]
        ),
        .testTarget(
            name: "AudioMixerEngineTests",
            dependencies: ["AudioMixerCore", "AudioMixerEngine"]
        )
    ]
)
