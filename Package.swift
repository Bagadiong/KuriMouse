// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "KuriMouse",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "KuriCore", targets: ["KuriCore"]),
        .executable(name: "kuri", targets: ["kuri"]),
        .executable(name: "KuriMouse", targets: ["KuriMouseApp"]),
    ],
    targets: [
        // Device detection, Logitech HID++ protocol, diagnostics. No UI.
        .target(
            name: "KuriCore",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("AppKit"),
            ]
        ),
        // Command-line probe used during development (`swift run kuri info`).
        .executableTarget(name: "kuri", dependencies: ["KuriCore"]),
        // The Mac app (SwiftUI). Packaged into KuriMouse.app by scripts/build-app.sh.
        .executableTarget(name: "KuriMouseApp", dependencies: ["KuriCore"]),
        .testTarget(name: "KuriCoreTests", dependencies: ["KuriCore"]),
    ]
)
