//
//  BootstrapManifest.swift
//  Irisin
//

import AptRepository
import Dog
import Foundation

/// What the jailbreak sets this device up with: the packages of the bundle's
/// `bootstrap-list-managed.plist` that are for the system it runs. The file
/// ships empty and is the jailbreak's to overwrite; its format is written in
/// it.
nonisolated struct BootstrapManifest: Codable, Equatable {
    struct Package: Codable, Hashable {
        let identity: String
        /// The one version to install and stay at; nil for the newest.
        var version: String?

        /// Whether a device with `installed` has what is asked for.
        func isSatisfied(by installed: String?) -> Bool {
            guard let installed else { return false }
            guard let version else { return true }
            return AptRepository.Package.compareVersion(installed, b: version) == .aIsEqualToB
        }
    }

    let packages: [Package]

    private struct File: Decodable {
        struct Entry: Decodable, SystemVersionBounded {
            let identity: String
            var version: String?
            var minimumSystemVersion: Int?
            var maximumSystemVersion: Int?
        }

        var packages: [Entry]?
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
        // a package named twice for one system is the first entry's
        var named: Set<String> = []
        let packages = (file.packages ?? [])
            .filter { $0.applies(to: majorVersion) }
            .map { Package(identity: $0.identity.lowercased(), version: $0.version) }
            .filter { named.insert($0.identity).inserted }
        return packages.isEmpty ? nil : BootstrapManifest(packages: packages)
    }

    /// The packages the device does not have, or has at another version than
    /// the one asked for.
    func missing(installedVersion: (String) -> String?) -> [Package] {
        packages.filter { !$0.isSatisfied(by: installedVersion($0.identity)) }
    }

    /// The blocked updates once the device has all of this: the packages with
    /// a version stay at it, and one only `previous` had a version for is
    /// free again. What the user blocked is left alone.
    func blockedUpdates(from blocked: [String], after previous: BootstrapManifest?) -> [String] {
        let pinned = packages.filter { $0.version != nil }.map(\.identity)
        let released = Set((previous?.packages ?? []).filter { $0.version != nil }.map(\.identity)).subtracting(pinned)
        return (blocked.filter { !released.contains($0) } + pinned).uniqued()
    }
}
