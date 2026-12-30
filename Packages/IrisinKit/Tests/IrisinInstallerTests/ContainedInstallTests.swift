import Foundation
@testable import IrisinInstaller
import IrisinProtocol
import Testing

/// Irisin inside another app: files and the database under a directory of
/// that app's own, no process started, nothing that names the directory.
struct ContainedInstallTests {
    private func layout(_ fixture: NativeInstallFixture) -> BootstrapLayout {
        .init(kind: .contained(root: fixture.root.path))
    }

    /// The whole job through the runner a host's process uses.
    private func run(
        _ fixture: NativeInstallFixture,
        install: [InstallerJob.Transaction.Item] = [],
        remove: [String] = []
    ) throws -> (status: Int32, events: [InstallerEvent]) {
        let status = (try? Data(contentsOf: fixture.database.appendingPathComponent("status"))) ?? Data()
        var events: [InstallerEvent] = []
        let runner = InstallerRunner(
            installRoot: fixture.root.path,
            layout: layout(fixture),
            system: .contained
        ) { events.append($0) }
        let result = runner.run(.transaction(.init(
            install: install,
            remove: remove,
            statusDigest: PackageArchive.sha256(status)
        )))
        return (result, events)
    }

    private func link(_ path: String, to target: String) -> PreparedEntry {
        PreparedEntry(path: path, kind: .symbolicLink, linkTarget: target, mode: 0o777, uid: 0, gid: 0, modificationTime: 0)
    }

    @Test func scriptsAreSkippedWithAWarningAndThePackageIsInstalled() throws {
        let fixture = try NativeInstallFixture()
        let marker = fixture.root.appendingPathComponent("ran").path
        let script = "#!/bin/sh\ntouch '\(marker)'\nexit 1\n"
        let item = try fixture.package(
            files: ["usr/lib/TweakInject/Example.dylib": "code"],
            controls: ["preinst": script, "postinst": script, "prerm": script, "postrm": script]
        )
        let installed = try run(fixture, install: [item])
        #expect(installed.status == 0)
        #expect(try fixture.status() == "install ok installed")
        #expect(try fixture.text("usr/lib/TweakInject/Example.dylib") == "code")
        for member in ["preinst", "postinst"] {
            #expect(installed.events.contains(.warning(.scriptSkipped(identity: "example.package", script: member))))
        }
        #expect(!installed.events.contains {
            if case .script = $0 {
                true
            } else {
                false
            }
        })

        let removed = try run(fixture, remove: ["example.package"])
        #expect(removed.status == 0)
        #expect(!FileManager.default.fileExists(atPath: fixture.root.appendingPathComponent("usr/lib/TweakInject/Example.dylib").path))
        #expect(removed.events.contains(.warning(.scriptSkipped(identity: "example.package", script: "prerm"))))
        #expect(!FileManager.default.fileExists(atPath: marker))
    }

    @Test func appsAndLaunchDaemonsArePlacedAndReported() throws {
        let fixture = try NativeInstallFixture()
        let item = try fixture.package(files: [
            "Applications/Example.app/Info.plist": "",
            "Library/LaunchDaemons/com.example.plist": "",
        ], links: [
            PreparedEntry(path: "Applications/Example.app", kind: .directory, mode: 0o755, uid: 0, gid: 0, modificationTime: 0),
        ])
        let result = try run(fixture, install: [item])
        #expect(result.status == 0)
        #expect(result.events.contains(.warning(.applicationNotRegistered(bundle: "/Applications/Example.app"))))
        #expect(result.events.contains(.warning(.launchDaemonNotLoaded(plist: "/Library/LaunchDaemons/com.example.plist"))))
        #expect(!result.events.contains(.warning(.homeScreenNeedsAttention)))
    }

    @Test func absoluteLinksAreWrittenRelative() throws {
        let fixture = try NativeInstallFixture()
        let item = try fixture.package(
            files: ["usr/lib/libexample.1.dylib": "code"],
            links: [
                link("usr/lib/libexample.dylib", to: "/usr/lib/libexample.1.dylib"),
                link("Library/Frameworks/Example", to: "/usr/lib/libexample.1.dylib"),
                link("usr/lib/near.dylib", to: "libexample.1.dylib"),
            ]
        )
        #expect(try run(fixture, install: [item]).status == 0)
        func target(_ path: String) throws -> String {
            try FileManager.default.destinationOfSymbolicLink(atPath: fixture.root.appendingPathComponent(path).path)
        }
        #expect(try target("usr/lib/libexample.dylib") == "libexample.1.dylib")
        #expect(try target("Library/Frameworks/Example") == "../../usr/lib/libexample.1.dylib")
        #expect(try target("usr/lib/near.dylib") == "libexample.1.dylib")
        #expect(try fixture.text("Library/Frameworks/Example") == "code")
    }

    @Test(arguments: [
        ("/usr/lib/a", "/usr/lib/b", "a"),
        ("/usr", "/usr/lib/b", ".."),
        ("/usr/lib", "/usr/lib/b", "."),
        ("/a", "/b", "a"),
        ("/", "/x/y", ".."),
    ])
    func relativePaths(target: String, link: String, expected: String) {
        #expect(BootstrapLayout.relativePath(to: target, from: link) == expected)
    }

    /// Both directory names a tweak may use are one directory, and it stays
    /// when the last tweak goes.
    @Test func tweaksOfEitherSpellingShareADirectoryThatOutlivesThem() throws {
        let fixture = try NativeInstallFixture()
        let files = FileManager.default
        try ContainedRoot.prepare(at: fixture.root.path, firmware: "16.1", architecture: "iphoneos-arm64e-lite")
        let injected = fixture.root.appendingPathComponent("usr/lib/TweakInject")
        let substrate = fixture.root.appendingPathComponent("Library/MobileSubstrate/DynamicLibraries")
        #expect(try files.destinationOfSymbolicLink(atPath: substrate.path) == "../../usr/lib/TweakInject")

        func directory(_ path: String) -> PreparedEntry {
            PreparedEntry(path: path, kind: .directory, mode: 0o755, uid: 0, gid: 0, modificationTime: 0)
        }
        let old = try fixture.package(
            "old.tweak",
            files: ["Library/MobileSubstrate/DynamicLibraries/Old.dylib": "old"],
            links: [
                directory("Library"),
                directory("Library/MobileSubstrate"),
                directory("Library/MobileSubstrate/DynamicLibraries"),
            ]
        )
        let new = try fixture.package(
            "new.tweak",
            files: ["usr/lib/TweakInject/New.dylib": "new"],
            links: [directory("usr"), directory("usr/lib"), directory("usr/lib/TweakInject")]
        )
        #expect(try run(fixture, install: [old, new]).status == 0)
        #expect(try fixture.text("usr/lib/TweakInject/Old.dylib") == "old")
        #expect(try fixture.text("Library/MobileSubstrate/DynamicLibraries/New.dylib") == "new")
        #expect(try run(fixture, remove: ["old.tweak", "new.tweak"]).status == 0)
        #expect(try files.destinationOfSymbolicLink(atPath: substrate.path) == "../../usr/lib/TweakInject")
        #expect(try files.contentsOfDirectory(atPath: injected.path).isEmpty)
    }

    @Test func modesAreTheAppsOwn() throws {
        let fixture = try NativeInstallFixture()
        let locked = PreparedEntry(path: "usr/share/locked", kind: .directory, mode: 0o2555, uid: 0, gid: 0, modificationTime: 0)
        let item = try fixture.package(files: ["usr/share/locked/file": "x"], links: [locked])
        #expect(try run(fixture, install: [item]).status == 0)
        let attributes = try FileManager.default.attributesOfItem(
            atPath: fixture.root.appendingPathComponent("usr/share/locked").path
        )
        #expect(attributes[.posixPermissions] as? Int == 0o755)
        #expect(try run(fixture, remove: ["example.package"]).status == 0)
    }

    /// iOS moves an app's container when it updates the app. A run that was
    /// cut short before the move is undone after it.
    @Test func anInterruptedRunIsRecoveredAfterTheRootMoved() throws {
        let files = FileManager.default
        let old = files.temporaryDirectory.appendingPathComponent("contained-" + UUID().uuidString).resolvingSymlinksInPath()
        let new = files.temporaryDirectory.appendingPathComponent("contained-" + UUID().uuidString).resolvingSymlinksInPath()
        defer {
            try? files.removeItem(at: old)
            try? files.removeItem(at: new)
        }
        let database = old.appendingPathComponent("Library/dpkg")
        try files.createDirectory(at: database.appendingPathComponent("info"), withIntermediateDirectories: true)
        let kept = old.appendingPathComponent("usr/lib/kept")
        try files.createDirectory(at: kept.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("before".utf8).write(to: kept)

        let interrupted = try PackageFilesystem(root: old, layout: .init(kind: .contained(root: old.path)), database: database)
        try interrupted.backup(kept)
        try Data("after".utf8).write(to: kept)
        try interrupted.noteWritten(kept)
        // nothing finishes it: the process is gone
        try files.moveItem(at: old, to: new)

        try ContainedRoot.prepare(at: new.path, firmware: "16.1", architecture: "iphoneos-arm64e-lite")
        #expect(try String(contentsOf: new.appendingPathComponent("usr/lib/kept"), encoding: .utf8) == "before")
        #expect(try files.contentsOfDirectory(atPath: new.appendingPathComponent("Library/dpkg/irisin-journal").path).isEmpty)
    }

    @Test(arguments: [
        InstallerJob.rebuildIconCache, .respring, .enterSafeMode, .reloadAirDrop, .registerOwnApplication,
        .bootstrapIrisinDaemon, .bootoutIrisinDaemon, .prepareUserHome,
        .checkPasswords, .changePassword(accounts: [.root], password: "Correct-horse-9"),
    ])
    func jobsThatLeaveTheInstallRootAreRefused(job: InstallerJob) throws {
        let fixture = try NativeInstallFixture()
        var events: [InstallerEvent] = []
        let runner = InstallerRunner(
            installRoot: fixture.root.path,
            layout: layout(fixture),
            system: .contained
        ) { events.append($0) }
        #expect(runner.run(job) == 64)
        #expect(events == [.failure(.invalidJob)])
    }
}
