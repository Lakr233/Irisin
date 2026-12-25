import Foundation
import IrisinProtocol

/// What the tweak directory of a contained install root holds, written beside
/// the packages for whoever loads them: Irisin installs a tweak and never
/// injects one. Every path is relative to the manifest, since iOS moves an
/// app's container when it updates the app.
public struct InjectionManifest: Codable, Equatable, Sendable {
    /// Which processes a tweak asks for, as its property list says.
    public struct Filter: Codable, Equatable, Sendable {
        public var bundles: [String] = []
        public var executables: [String] = []
        public var classes: [String] = []
        /// One of the three is enough. Otherwise each one named has to match.
        public var matchesAny = false
        /// The lowest CoreFoundation version, and the one it ends before.
        public var coreFoundationVersion: [Double] = []
    }

    public struct Plugin: Codable, Equatable, Sendable {
        /// The library's file name in `directory`.
        public var library: String
        /// The package that installed it; nil for a file nothing owns.
        public var package: String?
        public var packageVersion: String?
        /// nil for a library with no property list, or one that does not read.
        public var filter: Filter?
    }

    public static let fileName = "injection.json"
    public static let formatVersion = 1

    /// The version of this format.
    public var version = formatVersion
    /// Goes up by one each time anything else here changes.
    public var generation: Int
    public var architecture: String
    /// The tweak directory, from the manifest's own.
    public var directory: String
    /// In the order of their file names.
    public var plugins: [Plugin]

    /// No tweak installed, and nothing written down yet.
    public static func empty(architecture: String) -> InjectionManifest {
        .init(
            generation: 0,
            architecture: architecture,
            directory: String(ContainedRoot.tweakDirectory.dropFirst()),
            plugins: []
        )
    }

    /// The manifest under `root`, nil when there is none that reads.
    public static func read(at root: String) -> InjectionManifest? {
        guard let data = try? Data(contentsOf: location(in: root)) else { return nil }
        return try? JSONDecoder().decode(InjectionManifest.self, from: data)
    }

    /// Writes down what is there now. The file is replaced in one step, and
    /// only when something changed.
    @discardableResult
    public static func update(at root: String, architecture: String) throws -> InjectionManifest {
        let previous = read(at: root)
        var manifest = empty(architecture: architecture)
        manifest.generation = previous?.generation ?? 0
        manifest.plugins = plugins(at: root)
        if let previous, previous == manifest {
            return previous
        }
        manifest.generation += 1
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(manifest).write(to: location(in: root), options: .atomic)
        return manifest
    }

    public static func location(in root: String) -> URL {
        URL(fileURLWithPath: root).appendingPathComponent(fileName)
    }

    private static func plugins(at root: String) -> [Plugin] {
        let directory = root + ContainedRoot.tweakDirectory
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: directory)) ?? [])
            .filter { $0.hasSuffix(".dylib") && !$0.hasPrefix(".") }
            .sorted()
        guard !names.isEmpty else { return [] }
        let owners = (try? owners(at: root)) ?? [:]
        return names.map { name in
            let owner = owners[name]
            return Plugin(
                library: name,
                package: owner?.package,
                packageVersion: owner?.version,
                filter: filter(at: directory + "/" + name.dropLast(".dylib".count) + ".plist")
            )
        }
    }

    /// Library names to the installed package that lists them, under either
    /// name of the directory.
    private static func owners(at root: String) throws -> [String: (package: String, version: String?)] {
        let database = try PackageDatabase(directory: URL(fileURLWithPath: root + "/Library/dpkg"))
        let prefixes = [ContainedRoot.tweakDirectory, ContainedRoot.substrateDirectory].map { $0 + "/" }
        var owners: [String: (package: String, version: String?)] = [:]
        for (identity, fields) in database.records where PackageDatabase.isPresent(fields) {
            for path in try database.files(identity) where path.hasSuffix(".dylib") {
                guard let prefix = prefixes.first(where: path.hasPrefix) else { continue }
                owners[String(path.dropFirst(prefix.count))] = (identity, fields["version"])
            }
        }
        return owners
    }

    private static func filter(at path: String) -> Filter? {
        guard let data = FileManager.default.contents(atPath: path),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let filter = plist["Filter"] as? [String: Any]
        else { return nil }
        func strings(_ key: String) -> [String] {
            (filter[key] as? [Any])?.compactMap { $0 as? String } ?? []
        }
        return Filter(
            bundles: strings("Bundles"),
            executables: strings("Executables"),
            classes: strings("Classes"),
            matchesAny: (filter["Mode"] as? String)?.lowercased() == "any",
            coreFoundationVersion: (filter["CoreFoundationVersion"] as? [Any])?.compactMap {
                ($0 as? NSNumber)?.doubleValue
            } ?? []
        )
    }
}
