// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SpinloopDesktop",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "SpinloopDesktop", targets: ["SpinloopDesktop"])
    ],
    targets: [
        .target(
            name: "SpinloopDesktopCore",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .target(
            name: "SpinloopDesktopApp",
            dependencies: ["SpinloopDesktopCore"],
            exclude: ["Resources"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "SpinloopDesktop",
            dependencies: ["SpinloopDesktopApp", "SpinloopDesktopCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "SpinloopDesktopCoreTests",
            dependencies: ["SpinloopDesktopCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "SpinloopDesktopAppTests",
            dependencies: ["SpinloopDesktopApp"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
