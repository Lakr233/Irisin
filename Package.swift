// swift-tools-version: 5.9
// Written by Scripts/publish-framework.sh. Irisin itself is built from
// Irisin.xcworkspace; this is IrisinKit for other apps
// (Documentation/IrisinKit.md).

import PackageDescription

let package = Package(
    name: "IrisinKit",
    platforms: [.iOS(.v15)],
    products: [
        .library(name: "IrisinKit", targets: ["IrisinKit", "IrisinKitDependencies"]),
    ],
    dependencies: [
        .package(url: "https://github.com/Lakr233/wcdb.xcframework", from: "2.1.26102501"),
    ],
    targets: [
        .binaryTarget(
            name: "IrisinKit",
            url: "https://github.com/Lakr233/Irisin/releases/download/storage.5.3.2/IrisinKit.xcframework.zip",
            checksum: "0cf7030c2a9e54b795f6577f356b23f3e36df2bc3b9bc244432681211bc0a59f"
        ),
        // a binary target has no dependencies of its own
        .target(
            name: "IrisinKitDependencies",
            dependencies: [.product(name: "WCDBSwift", package: "wcdb.xcframework")],
            path: "IrisinFramework/Package"
        ),
    ]
)
