//
//  HostEnvironment.swift
//  Irisin
//

import Foundation
import IrisinClient
import IrisinProtocol

/// What the process around Irisin decides for it. This is the app's own
/// answer: it is the whole process, finds the bootstrap itself and asks
/// irisind for anything privileged.
///
/// `IrisinKit`, the framework another app embeds, compiles
/// `IrisinFramework/Host/HostEnvironment.swift` in place of this file, with
/// the same names and what that app passed in. Code both of them compile asks
/// here instead of reaching for `Bundle.main` or a home directory.
nonisolated enum HostEnvironment {
    /// Whether another app embeds this copy.
    static let isEmbedded = false

    /// The catalogue, repositories, settings and logs.
    static let documentsDirectory = FileManager.default
        .urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent(IrisinWire.appDataFolderName)

    /// Finished downloads.
    static let downloadsDirectory = documentsDirectory.appendingPathComponent("Downloads")

    /// Downloads under way. In a caches folder named after the app: it has no
    /// container, and `Library/Caches` is shared with every other app without
    /// one.
    static let partialDownloadsDirectory = FileManager.default
        .urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("wiki.qaq.irisin/PartialDownloads")

    /// Where packages are installed, when that is not a bootstrap to find
    /// (`JailbreakRoot`).
    static let installRoot: String? = nil

    /// The packages' architecture, when that is not the bootstrap's
    /// (`PackagedArchitecture`).
    static let architecture: String? = nil

    /// The other architectures a suite repository's index is looked for under.
    static let indexFallbacks = BootstrapArchitecture.probeOrder.map(\.rawValue)

    /// The bundle with Irisin's resources and version.
    static let resources = Bundle.main

    /// Where its strings are looked up; nil is the main bundle.
    static let strings: Bundle? = nil

    /// How dates and lists are written.
    static var locale: Locale {
        .current
    }

    static func makeLink() -> DaemonLink {
        DaemonLink()
    }

    /// Before a transaction is handed to the installer. An error stops it.
    static func transactionWillBegin(_: InstallerJob.Transaction) async throws {}

    /// Once a transaction is over and the installed packages have been read
    /// again.
    static func transactionDidEnd(_: InstallerJob.Transaction, succeeded _: Bool) async {}
}
