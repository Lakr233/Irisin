import Foundation
import IrisinClient
import IrisinProtocol

/// `IrisinShared/Application/HostEnvironment.swift` for a copy inside another
/// app: the same names, answered with that app's configuration.
nonisolated enum HostEnvironment {
    static let isEmbedded = true

    static var documentsDirectory: URL {
        EmbeddedHost.current.documentsDirectory
    }

    static var downloadsDirectory: URL {
        EmbeddedHost.current.archivesDirectory.appendingPathComponent("Downloads")
    }

    static var partialDownloadsDirectory: URL {
        EmbeddedHost.current.archivesDirectory.appendingPathComponent("PartialDownloads")
    }

    static var installRoot: String? {
        EmbeddedHost.current.installRoot
    }

    static var architecture: String? {
        EmbeddedHost.current.architecture
    }

    /// None: a package for another architecture does not install here.
    static let indexFallbacks: [String] = []

    static let resources = Bundle(for: EmbeddedInterfaceController.self)

    /// The user's own language, of the ones Irisin has. A bundle that is not
    /// the main one is otherwise held to the languages the app around it has,
    /// and so is `Locale.current`.
    private static let language = Bundle.preferredLocalizations(
        from: resources.localizations.filter { $0 != "Base" },
        forPreferences: Locale.preferredLanguages
    ).first ?? "en"

    static let strings: Bundle? = resources.path(forResource: language, ofType: "lproj")
        .flatMap(Bundle.init(path:)) ?? resources

    /// That language, with the region the user set.
    static let locale: Locale = {
        guard let region = (Locale.current as NSLocale).countryCode else { return Locale(identifier: language) }
        return Locale(identifier: language + "_" + region)
    }()

    static func makeLink() -> DaemonLink {
        DaemonLink(installer: .contained(installRoot: EmbeddedHost.current.installRoot))
    }

    static func transactionWillBegin(_ transaction: InstallerJob.Transaction) async throws {
        try await IrisinSession.current?.willBegin(transaction)
    }

    static func transactionDidEnd(_ transaction: InstallerJob.Transaction, succeeded: Bool) async {
        await IrisinSession.current?.didEnd(transaction, succeeded: succeeded)
    }
}

/// Foundation's `String(localized:)` looks in the main bundle, which is the
/// other app's. Declared in this module and with nothing left to default,
/// this one is what every call here means.
nonisolated extension String {
    init(localized value: String.LocalizationValue) {
        self.init(localized: value, table: nil, bundle: HostEnvironment.strings, locale: HostEnvironment.locale, comment: nil)
    }
}
