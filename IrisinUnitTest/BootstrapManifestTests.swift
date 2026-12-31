import AptRepository
import Foundation
@testable import irisin
import Testing

struct BootstrapManifestTests {
    private func read(_ manifest: Any?, majorVersion: Int = 17) throws -> BootstrapManifest? {
        let files = FileManager.default
        let directory = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: directory) }
        if let manifest {
            let data = try manifest as? Data
                ?? PropertyListSerialization.data(fromPropertyList: manifest, format: .xml, options: 0)
            try data.write(to: directory.appendingPathComponent("bootstrap-list-managed.plist"))
        }
        return BootstrapManifest.read(in: directory, majorVersion: majorVersion)
    }

    /// The file is there for the jailbreak to find, and asks for nothing.
    @Test func bundleShipsAnEmptyManifest() throws {
        let directory = try #require(Bundle.main.resourceURL)
        let file = directory.appendingPathComponent("bootstrap-list-managed.plist")
        let content = try PropertyListSerialization.propertyList(from: Data(contentsOf: file), format: nil)
        let lists = try #require(content as? [String: [String]])
        #expect(lists == ["packages": []])
        #expect(BootstrapManifest.read(in: directory, majorVersion: 17) == nil)
    }

    @Test func readsPackagesAndTheirVersions() throws {
        let manifest = try #require(try read(["packages": [
            ["identity": "Com.Example.Tweak", "version": "1:2.0-1"],
            ["identity": "tool"],
            ["identity": "tool", "version": "9"],
        ]]))
        #expect(manifest.packages == [
            .init(identity: "com.example.tweak", version: "1:2.0-1"),
            .init(identity: "tool"),
        ])
    }

    /// The page has Not Now unless the jailbreak says otherwise.
    @Test func leavesNotNowOutOnlyWhenTold() throws {
        let packages = [["identity": "tool"]]
        #expect(try read(["packages": packages])?.allowsNotNow == true)
        #expect(try read(["packages": packages, "allowsNotNow": true])?.allowsNotNow == true)
        #expect(try read(["packages": packages, "allowsNotNow": false])?.allowsNotNow == false)
    }

    /// One package may stay at a version of its own on each system.
    @Test func entriesKeepToTheirSystemVersions() throws {
        let file: [String: Any] = ["packages": [
            ["identity": "hook", "version": "1.0", "maximumSystemVersion": 16],
            ["identity": "hook", "version": "2.0", "minimumSystemVersion": 17],
            ["identity": "both"],
        ]]
        #expect(try read(file, majorVersion: 16)?.packages
            == [.init(identity: "hook", version: "1.0"), .init(identity: "both")])
        #expect(try read(file, majorVersion: 17)?.packages
            == [.init(identity: "hook", version: "2.0"), .init(identity: "both")])
    }

    /// An entry for another system is not part of what this device was asked:
    /// editing it does not make the manifest a new one here, and neither does
    /// Not Now. A version does.
    @Test func whatMakesAManifestNew() throws {
        let before = try read(["packages": [["identity": "tool"]]])
        let after = try read(["packages": [["identity": "tool"], ["identity": "old", "maximumSystemVersion": 15]]])
        #expect(before == after)
        #expect(try read(["packages": [["identity": "tool"]], "allowsNotNow": false]) == before)
        #expect(try read(["packages": [["identity": "tool"], ["identity": "more"]]]) != before)
        #expect(try read(["packages": [["identity": "tool", "version": "1.0"]]]) != before)
    }

    @Test func nothingToDoReadsAsNoManifest() throws {
        #expect(try read(nil) == nil)
        #expect(try read([String: Any]()) == nil)
        #expect(try read(["packages": [Any]()]) == nil)
        #expect(try read(["packages": [["identity": "old", "maximumSystemVersion": 15]]]) == nil)
        #expect(try read(Data("not a list".utf8)) == nil)
        #expect(try read(["packages": ["tool"]]) == nil)
    }

    /// Any version of a package named without one will do; one named with a
    /// version is missing at every other, newer included.
    @Test func missingIsWhatTheDeviceDoesNotHaveAsAsked() {
        let manifest = BootstrapManifest(packages: [
            .init(identity: "any"), .init(identity: "pinned", version: "2.0"),
        ])
        func missing(_ installed: [String: String]) -> [String] {
            manifest.missing { installed[$0] }.map(\.identity)
        }
        #expect(missing([:]) == ["any", "pinned"])
        #expect(missing(["any": "0.1", "pinned": "2.0"]) == [])
        #expect(missing(["any": "0.1", "pinned": "1.9"]) == ["pinned"])
        #expect(missing(["any": "0.1", "pinned": "2.1"]) == ["pinned"])
    }

    /// A block a manifest put there goes when a later one has no version for
    /// the package. The user's own stays, also on a package a manifest named.
    @Test func versionsAskedForBlockUpdates() {
        var blocked = ["user", "a"]
        var own: [String] = []
        BootstrapManifest(packages: [
            .init(identity: "any"), .init(identity: "a", version: "1"),
            .init(identity: "b", version: "1"), .init(identity: "c", version: "1"),
        ]).blockUpdates(in: &blocked, own: &own)
        #expect(blocked == ["user", "a", "b", "c"])
        #expect(own == ["b", "c"])
        BootstrapManifest(packages: [.init(identity: "a"), .init(identity: "b"), .init(identity: "c", version: "2")])
            .blockUpdates(in: &blocked, own: &own)
        #expect(blocked == ["user", "a", "c"])
        #expect(own == ["c"])
    }

    /// What is on disk is read back at the next launch to tell a manifest
    /// already carried out from a new one. 5.3.0 wrote the packages alone.
    @Test func survivesItsRecord() throws {
        let manifest = BootstrapManifest(
            packages: [.init(identity: "one"), .init(identity: "two", version: "1.0")],
            allowsNotNow: false
        )
        #expect(try JSONDecoder().decode(BootstrapManifest.self, from: JSONEncoder().encode(manifest)) == manifest)
        let record = Data(#"{"packages":[{"identity":"one"},{"identity":"two","version":"1.0"}]}"#.utf8)
        #expect(try JSONDecoder().decode(BootstrapManifest.self, from: record) == manifest)
    }
}
