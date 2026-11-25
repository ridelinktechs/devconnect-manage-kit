// swift-tools-version:5.9
import PackageDescription

// The native iOS SDK lives in client_sdks/devconnect-ios. This manifest sits at
// the repo root because SwiftPM only resolves remote packages from there.
let package = Package(
    name: "DevConnect",
    platforms: [.iOS(.v14), .macOS(.v12)],
    products: [
        .library(name: "DevConnect", targets: ["DevConnect"]),
    ],
    targets: [
        .target(
            name: "DevConnectSignals",
            path: "client_sdks/devconnect-ios/Sources/DevConnectSignals"
        ),
        .target(
            name: "DevConnect",
            dependencies: ["DevConnectSignals"],
            path: "client_sdks/devconnect-ios/Sources/DevConnect"
        ),
        .testTarget(
            name: "DevConnectTests",
            dependencies: ["DevConnect", "DevConnectSignals"],
            path: "client_sdks/devconnect-ios/Tests/DevConnectTests"
        ),
    ]
)
