public import Foundation
import IrisinInstaller

/// The tweaks that are installed, for your app to load. Irisin installs them
/// and never injects one.
///
/// The same is in `manifest`, as JSON, for a process that does not link this
/// framework.
public nonisolated struct IrisinInjection: Equatable, Sendable {
    /// The directory with every tweak's library and property list.
    public let directory: URL
    /// `injection.json`. Replaced in one step whenever `generation` changes.
    public let manifest: URL
    /// Goes up by one each time the tweaks change.
    public let generation: Int
    /// In the order of their file names.
    public let plugins: [IrisinPlugin]
}

public nonisolated struct IrisinPlugin: Equatable, Sendable {
    /// Which processes a tweak asks for.
    public struct Filter: Equatable, Sendable {
        public let bundles: [String]
        public let executables: [String]
        public let classes: [String]
        /// One of the three is enough. Otherwise each one named has to match.
        public let matchesAny: Bool
        /// The lowest CoreFoundation version, and the one it ends before.
        /// Empty for any.
        public let coreFoundationVersion: [Double]
    }

    public let library: URL
    /// The package that installed it.
    public let package: String?
    public let packageVersion: String?
    /// nil for a library that names no processes.
    public let filter: Filter?
}

nonisolated extension IrisinInjection {
    init(_ manifest: InjectionManifest, root: String) {
        let location = InjectionManifest.location(in: root)
        let directory = location.deletingLastPathComponent().appendingPathComponent(manifest.directory, isDirectory: true)
        self.init(
            directory: directory,
            manifest: location,
            generation: manifest.generation,
            plugins: manifest.plugins.map { plugin in
                IrisinPlugin(
                    library: directory.appendingPathComponent(plugin.library),
                    package: plugin.package,
                    packageVersion: plugin.packageVersion,
                    filter: plugin.filter.map {
                        .init(
                            bundles: $0.bundles,
                            executables: $0.executables,
                            classes: $0.classes,
                            matchesAny: $0.matchesAny,
                            coreFoundationVersion: $0.coreFoundationVersion
                        )
                    }
                )
            }
        )
    }
}
