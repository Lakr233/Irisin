//
//  BootstrapManifest.swift
//  Irisin
//

import AptRepository
import Dog
import Foundation

/// What the jailbreak sets this device up with: the entries of the bundle's
/// `bootstrap-list-managed.plist` that are for the system it runs. The file
/// ships empty and is the jailbreak's to overwrite; its format is written in
/// it.
nonisolated struct BootstrapManifest: Codable, Equatable {
    let repositories: [RepositorySource]
    /// Package identifiers.
    let packages: [String]

    private struct File: Decodable {
        struct Package: Decodable, SystemVersionBounded {
            let identity: String
            var minimumSystemVersion: Int?
            var maximumSystemVersion: Int?
        }

        var repositories: [RecommendedRepositories.Entry]?
        var packages: [Package]?
    }

    static let name = "bootstrap-list-managed"

    /// This app's, as its bundle has it.
    static var current: BootstrapManifest? {
        guard let directory = HostEnvironment.resources.resourceURL else { return nil }
        return read(in: directory, majorVersion: ProcessInfo.processInfo.operatingSystemVersion.majorVersion)
    }

    /// Nil for a file that is missing, does not read or asks nothing of this
    /// system.
    static func read(in directory: URL, majorVersion: Int) -> BootstrapManifest? {
        let location = directory.appendingPathComponent(name).appendingPathExtension("plist")
        guard FileManager.default.fileExists(atPath: location.path) else { return nil }
        let file: File
        do {
            file = try PropertyListDecoder().decode(File.self, from: Data(contentsOf: location))
        } catch {
            Dog.shared.join(
                "Bootstrap",
                "\(location.lastPathComponent) does not read: \(error.localizedDescription)",
                level: .error
            )
            return nil
        }
        let repositories = (file.repositories ?? [])
            .filter { $0.applies(to: majorVersion) }
            .compactMap { entry -> RepositorySource? in
                let source = RepositorySource(line: entry.source)
                if source == nil {
                    Dog.shared.join("Bootstrap", "manifest names a malformed source: \(entry.source)", level: .error)
                }
                return source
            }
        let packages = (file.packages ?? [])
            .filter { $0.applies(to: majorVersion) }
            .map { $0.identity.lowercased() }
        guard !repositories.isEmpty || !packages.isEmpty else { return nil }
        return BootstrapManifest(repositories: repositories.uniqued(), packages: packages.uniqued())
    }

    /// Whether the device has all of it: every repository added and every
    /// package installed.
    func isCarriedOut(repositories added: Set<URL>, isInstalled: (String) -> Bool) -> Bool {
        repositories.allSatisfy { added.contains($0.url) } && packages.allSatisfy(isInstalled)
    }
}
