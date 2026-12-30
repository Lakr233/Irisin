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
        #expect(lists == ["repositories": [], "packages": []])
        #expect(BootstrapManifest.read(in: directory, majorVersion: 17) == nil)
    }

    @Test func readsBothLists() throws {
        let manifest = try #require(try read([
            "repositories": [["source": "deb https://a.example 2000 main"], ["source": "https://b.example/"]],
            "packages": [["identity": "Com.Example.Tweak"], ["identity": "tool"], ["identity": "tool"]],
        ]))
        #expect(manifest.repositories.map(\.line) == ["deb https://a.example 2000 main", "https://b.example"])
        #expect(manifest.packages == ["com.example.tweak", "tool"])
    }

    @Test func eitherListMayBeLeftOut() throws {
        #expect(try read(["packages": [["identity": "tool"]]])?.packages == ["tool"])
        #expect(try read(["repositories": [["source": "https://a.example"]]])?.repositories.count == 1)
    }

    @Test func entriesKeepToTheirSystemVersions() throws {
        let file: [String: Any] = [
            "repositories": [
                ["source": "https://old.example", "maximumSystemVersion": 16],
                ["source": "https://new.example", "minimumSystemVersion": 17],
            ],
            "packages": [["identity": "old", "maximumSystemVersion": 16], ["identity": "both"]],
        ]
        let old = try #require(try read(file, majorVersion: 16))
        #expect(old.repositories.map(\.line) == ["https://old.example"])
        #expect(old.packages == ["old", "both"])
        let new = try #require(try read(file, majorVersion: 17))
        #expect(new.repositories.map(\.line) == ["https://new.example"])
        #expect(new.packages == ["both"])
    }

    /// An entry for another system is not part of what this device was asked:
    /// editing it does not make the manifest a new one here.
    @Test func editsForOtherSystemsLeaveTheManifestTheSame() throws {
        let before = try read(["packages": [["identity": "tool"]]])
        let after = try read(["packages": [["identity": "tool"], ["identity": "old", "maximumSystemVersion": 15]]])
        #expect(before == after)
        #expect(try read(["packages": [["identity": "tool"], ["identity": "more"]]]) != before)
    }

    @Test func nothingToDoReadsAsNoManifest() throws {
        #expect(try read(nil) == nil)
        #expect(try read(["repositories": [Any](), "packages": [Any]()]) == nil)
        #expect(try read(["packages": [["identity": "old", "maximumSystemVersion": 15]]]) == nil)
        #expect(try read(Data("not a list".utf8)) == nil)
        #expect(try read(["packages": ["tool"]]) == nil)
    }

    @Test func malformedSourceIsLeftOut() throws {
        let manifest = try read(["repositories": [["source": "deb https://a.example 2000"], ["source": "https://b.example"]]])
        #expect(manifest?.repositories.map(\.line) == ["https://b.example"])
    }

    @Test func carriedOutTakesEveryRepositoryAndPackage() throws {
        let manifest = try #require(try read([
            "repositories": [["source": "https://a.example"]],
            "packages": [["identity": "one"], ["identity": "two"]],
        ]))
        let added: Set<URL> = try [#require(URL(string: "https://a.example"))]
        #expect(manifest.isCarriedOut(repositories: added) { ["one", "two", "three"].contains($0) })
        #expect(!manifest.isCarriedOut(repositories: added) { $0 == "one" })
        #expect(!manifest.isCarriedOut(repositories: []) { _ in true })
    }

    /// What is on disk is read back at the next launch to tell a manifest
    /// already carried out from a new one.
    @Test func survivesItsRecord() throws {
        let manifest = try #require(try read([
            "repositories": [["source": "deb https://a.example 2000 main"]],
            "packages": [["identity": "one"]],
        ]))
        #expect(try JSONDecoder().decode(BootstrapManifest.self, from: JSONEncoder().encode(manifest)) == manifest)
    }
}
