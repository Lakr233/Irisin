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
            url: "https://github.com/Lakr233/Irisin/releases/download/storage.5.3.1/IrisinKit.xcframework.zip",
            checksum: "a08f763b47b289a39aab89ec0b212e0049b89fd316c84d7de7e17933fd637e8a"
        ),
        // a binary target has no dependencies of its own
        .target(
            name: "IrisinKitDependencies",
            dependencies: [.product(name: "WCDBSwift", package: "wcdb.xcframework")],
            path: "IrisinFramework/Package"
        ),
    ]
)
