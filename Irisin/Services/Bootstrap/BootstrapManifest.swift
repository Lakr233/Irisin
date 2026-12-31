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
    /// Whether the page that offers this has Not Now.
    var allowsNotNow = true

    /// What was asked of the device is all that is recorded and compared: a
    /// manifest carried out stays so when only the way it is offered changes.
    private enum CodingKeys: CodingKey {
        case packages
    }

    static func == (one: Self, other: Self) -> Bool {
        one.packages == other.packages
    }

    private struct File: Decodable {
        struct Entry: Decodable, SystemVersionBounded {
            let identity: String
            var version: String?
            var minimumSystemVersion: Int?
            var maximumSystemVersion: Int?
        }

        var packages: [Entry]?
        var allowsNotNow: Bool?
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
        guard !packages.isEmpty else { return nil }
        return BootstrapManifest(packages: packages, allowsNotNow: file.allowsNotNow ?? true)
    }

    /// The packages the device does not have, or has at another version than
    /// the one asked for.
    func missing(installedVersion: (String) -> String?) -> [Package] {
        packages.filter { !$0.isSatisfied(by: installedVersion($0.identity)) }
    }

    /// Keeps the packages named with a version from being updated, once the
    /// device has all of this. `own` is which of the `blocked` updates a
    /// manifest put there: one this manifest has no version for any more is
    /// free again, and what the user blocked never is.
    func blockUpdates(in blocked: inout [String], own: inout [String]) {
        let pinned = packages.filter { $0.version != nil }.map(\.identity)
        blocked.removeAll { own.contains($0) && !pinned.contains($0) }
        let added = pinned.filter { !blocked.contains($0) }
        blocked += added
        own = own.filter(pinned.contains) + added
    }
}
