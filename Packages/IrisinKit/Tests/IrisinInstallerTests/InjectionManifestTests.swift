import Foundation
@testable import IrisinInstaller
import IrisinProtocol
import Testing

/// `injection.json`: what an app that has Irisin inside reads to load tweaks.
struct InjectionManifestTests {
    private let filter = """
    <?xml version="1.0" encoding="UTF-8"?>
    <plist version="1.0"><dict><key>Filter</key><dict>
    <key>Bundles</key><array><string>com.apple.springboard</string></array>
    <key>Executables</key><array><string>backboardd</string></array>
    <key>Mode</key><string>Any</string>
    <key>CoreFoundationVersion</key><array><real>1740.0</real></array>
    </dict></dict></plist>
    """

    private func run(
        _ fixture: NativeInstallFixture,
        install: [InstallerJob.Transaction.Item] = [],
        remove: [String] = []
    ) -> Int32 {
        let status = (try? Data(contentsOf: fixture.database.appendingPathComponent("status"))) ?? Data()
        return InstallerRunner(
            installRoot: fixture.root.path,
            layout: .init(kind: .contained(root: fixture.root.path)),
            system: .contained
        ) { _ in }.run(.transaction(.init(
            install: install,
            remove: remove,
            statusDigest: PackageArchive.sha256(status)
        )))
    }

    @Test func aTweakIsListedWithItsPackageAndFilterUntilItIsRemoved() throws {
        let fixture = try NativeInstallFixture()
        let root = fixture.root.path
        let empty = try InjectionManifest.update(at: root, architecture: "iphoneos-arm64e-lite")
        #expect(empty.plugins.isEmpty)
        #expect(empty.generation == 1)

        let item = try fixture.package(files: [
            "usr/lib/TweakInject/Example.dylib": "code",
            "usr/lib/TweakInject/Example.plist": filter,
        ])
        #expect(run(fixture, install: [item]) == 0)
        let installed = try InjectionManifest.update(at: root, architecture: "iphoneos-arm64e-lite")
        #expect(installed.generation == 2)
        #expect(installed.directory == "usr/lib/TweakInject")
        let plugin = try #require(installed.plugins.first)
        #expect(installed.plugins.count == 1)
        #expect(plugin.library == "Example.dylib")
        #expect(plugin.package == "example.package")
        #expect(plugin.packageVersion != nil)
        #expect(plugin.filter == .init(
            bundles: ["com.apple.springboard"],
            executables: ["backboardd"],
            matchesAny: true,
            coreFoundationVersion: [1740]
        ))
        #expect(InjectionManifest.read(at: root) == installed)

        #expect(run(fixture, remove: ["example.package"]) == 0)
        let removed = try InjectionManifest.update(at: root, architecture: "iphoneos-arm64e-lite")
        #expect(removed.plugins.isEmpty)
        #expect(removed.generation == 3)
    }

    @Test func nothingIsWrittenWhenNothingChanged() throws {
        let fixture = try NativeInstallFixture()
        let root = fixture.root.path
        try InjectionManifest.update(at: root, architecture: "a")
        let location = InjectionManifest.location(in: root).path
        let before = try FileManager.default.attributesOfItem(atPath: location)[.systemFileNumber] as? Int
        #expect(try InjectionManifest.update(at: root, architecture: "a").generation == 1)
        let after = try FileManager.default.attributesOfItem(atPath: location)[.systemFileNumber] as? Int
        #expect(before == after)
        #expect(try InjectionManifest.update(at: root, architecture: "b").generation == 2)
    }

    @Test func aLibraryNothingOwnsHasNoPackageAndNoFilter() throws {
        let fixture = try NativeInstallFixture()
        let directory = fixture.root.appendingPathComponent("usr/lib/TweakInject")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("code".utf8).write(to: directory.appendingPathComponent("Loose.dylib"))
        try Data("not a plist".utf8).write(to: directory.appendingPathComponent("Loose.plist"))
        let manifest = try InjectionManifest.update(at: fixture.root.path, architecture: "a")
        #expect(manifest.plugins == [.init(library: "Loose.dylib")])
    }
}
