// swift-tools-version: 6.0

import PackageDescription

/// MarkdownView, vendored from Lakr233/MarkdownView 4.9.4 for UIKit alone,
/// without math, code highlighting, SwiftUI wrapper, or streaming view.
/// README.md says what changed.
let package = Package(
    name: "MarkdownView",
    platforms: [
        .iOS(.v15),
    ],
    products: [
        .library(name: "MarkdownView", targets: ["MarkdownView"]),
        .library(name: "MarkdownParser", targets: ["MarkdownParser"]),
    ],
    dependencies: [
        .package(url: "https://github.com/Lakr233/Litext", from: "3.8.3"),
        .package(url: "https://github.com/swiftlang/swift-cmark", from: "0.9.0"),
        .package(url: "https://github.com/nicklockwood/LRUCache", from: "1.3.0"),
    ],
    targets: [
        .target(
            name: "MarkdownView",
            dependencies: [
                "Litext",
                "MarkdownParser",
                "LRUCache",
            ]
        ),
        .target(
            name: "MarkdownParser",
            dependencies: [
                .product(name: "cmark-gfm", package: "swift-cmark"),
                .product(name: "cmark-gfm-extensions", package: "swift-cmark"),
            ]
        ),
    ]
)
