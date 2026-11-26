// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "devconnect_manage_kit",
    platforms: [
        .iOS("13.0")
    ],
    products: [
        .library(name: "devconnect-manage-kit", targets: ["devconnect_manage_kit"])
    ],
    dependencies: [
        .package(name: "FlutterFramework", path: "../FlutterFramework")
    ],
    targets: [
        .target(
            name: "devconnect_manage_kit",
            dependencies: [
                .product(name: "FlutterFramework", package: "FlutterFramework")
            ]
        )
    ]
)
