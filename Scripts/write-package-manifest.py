#!/usr/bin/env python3
"""Write or check the Package.swift at the root, which names a published IrisinKit.

Usage: write-package-manifest.py <version> <checksum>
       write-package-manifest.py --check <version> <zip>
"""

import hashlib
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MANIFEST = ROOT / "Package.swift"
TEMPLATE = """\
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
            url: "https://github.com/Lakr233/Irisin/releases/download/storage.@VERSION@/IrisinKit.xcframework.zip",
            checksum: "@CHECKSUM@"
        ),
        // a binary target has no dependencies of its own
        .target(
            name: "IrisinKitDependencies",
            dependencies: [.product(name: "WCDBSwift", package: "wcdb.xcframework")],
            path: "IrisinFramework/Package"
        ),
    ]
)
"""


def manifest(version: str, checksum: str) -> str:
    return TEMPLATE.replace("@VERSION@", version).replace("@CHECKSUM@", checksum)


def main() -> int:
    arguments = sys.argv[1:]
    if len(arguments) == 3 and arguments[0] == "--check":
        _, version, archive = arguments
        checksum = hashlib.sha256(Path(archive).read_bytes()).hexdigest()
        if not MANIFEST.is_file() or MANIFEST.read_text(encoding="utf-8") != manifest(version, checksum):
            print(f"error: Package.swift does not name IrisinKit {version}, {checksum}", file=sys.stderr)
            return 65
        print(f"ok: Package.swift names IrisinKit {version}")
        return 0
    if len(arguments) == 2 and not arguments[0].startswith("-"):
        MANIFEST.write_text(manifest(*arguments), encoding="utf-8")
        return 0
    print(__doc__, file=sys.stderr)
    return 64


if __name__ == "__main__":
    sys.exit(main())
