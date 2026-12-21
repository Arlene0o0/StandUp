// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "StandUp",
    platforms: [.macOS("14.2")],
    products: [.executable(name: "StandUp", targets: ["StandUp"])],
    targets: [
        .executableTarget(
            name: "StandUp",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("CoreMediaIO"),
                .linkedFramework("CoreGraphics")
            ]
        )
    ]
)
