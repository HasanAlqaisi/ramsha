// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Ramsha",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "Ramsha", targets: ["Ramsha"])
    ],
    dependencies: [
        // Automatic updates. The framework is copied into Ramsha.app/Contents/Frameworks by scripts/build-app.sh.
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1")
    ],
    targets: [
        .executableTarget(
            name: "Ramsha",
            dependencies: [.product(name: "Sparkle", package: "Sparkle")],
            path: "Sources/Ramsha",
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        )
    ]
)
