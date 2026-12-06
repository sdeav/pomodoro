// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "PomodoroCore",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "PomodoroCore", targets: ["PomodoroCore"]),
    ],
    targets: [
        .target(name: "PomodoroCore", resources: [.copy("Resources/Sounds")]),
        .testTarget(name: "PomodoroCoreTests", dependencies: ["PomodoroCore"]),
    ]
)
