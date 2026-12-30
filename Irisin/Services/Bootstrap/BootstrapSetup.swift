//
//  BootstrapSetup.swift
//  Irisin
//

import AptRepository
import AptResolver
import Combine
import Dog
import Foundation

/// Carries out the jailbreak's `BootstrapManifest`, once. What says it is done
/// is the device and not the page that did it (`BootstrapInstallController`): a
/// run the app did not live to see the end of, a second try, or the user
/// installing the same packages some other way all count.
enum BootstrapSetup {
    /// The manifest still to carry out; nil when there is none, or it was.
    private(set) static var pending: BootstrapManifest?
    /// The page that offers it (`WelcomeBootstrapController`) has been up since
    /// the app launched. It comes up once a launch; after Not Now it waits for
    /// the next one.
    static var wasShown = false

    /// The last manifest this device had all of.
    private static let carriedOutStore = Stored<BootstrapManifest?>(
        key: "bootstrap.carriedOutManifest",
        defaultValue: nil
    )
    private static var isLoaded = false
    private static var subscription: AnyCancellable?

    /// Reads the manifest, once per process and once the engines are up.
    static func load() {
        guard !isLoaded else { return }
        isLoaded = true
        guard let manifest = BootstrapManifest.current, manifest != carriedOutStore.wrappedValue else { return }
        pending = manifest
        // an operation reads the installed packages back, which posts this,
        // before its page offers a button that may end the app
        subscription = NotificationCenter.default.publisher(for: PackageCenter.packageRecordChanged)
            .receive(on: DispatchQueue.main)
            .sink { _ in settle() }
        settle()
        // with nothing to install there is nothing to ask about
        if pending != nil, missingPackages(of: manifest).isEmpty {
            addRepositories(of: manifest)
            settle()
        }
    }

    /// Records the pending manifest once the device has all of it.
    static func settle() {
        guard let manifest = pending,
              manifest.isCarriedOut(
                  repositories: Set(RepositoryCenter.default.obtainRepositoryUrls()),
                  isInstalled: isInstalled
              )
        else { return }
        carriedOutStore.wrappedValue = manifest
        pending = nil
        subscription = nil
        Dog.shared.join("Bootstrap", "manifest carried out", level: .info)
    }

    /// Configured, not only unpacked: a run that stopped partway leaves a
    /// package dpkg lists and the user cannot use.
    private static func isInstalled(_ identity: String) -> Bool {
        PackageCenter.default.obtainPackageInstallationInfo(with: identity)?
            .representObject.latestMetadata?["status"]?.hasSuffix(" installed") == true
    }

    static func missingPackages(of manifest: BootstrapManifest) -> [String] {
        manifest.packages.filter { !isInstalled($0) }
    }

    /// Adds the manifest's repositories and refreshes each, one already added
    /// too: it may have been read before it offered what is asked for.
    static func addRepositories(of manifest: BootstrapManifest) {
        let center = RepositoryCenter.default
        for source in manifest.repositories {
            if center.repositories[source.url] == nil {
                center.registerRepository(source)
            } else {
                center.dispatchUpdateOnRepository(withUrl: source.url)
            }
        }
    }

    /// Returns once every repository of the manifest has been read or has
    /// failed. One that failed stays added, as one the user adds does.
    static func repositoriesRefreshed(of manifest: BootstrapManifest) async {
        let center = RepositoryCenter.default
        while !Task.isCancelled,
              manifest.repositories.contains(where: { center.isRepositoryPreparedForUpdate(withUrl: $0.url) })
        {
            try? await Task.sleep(continuousSeconds: 0.25)
        }
    }

    /// Queues the packages that are missing, which starts their downloads.
    /// Why it could not, or nil. The manifest's repositories are asked first:
    /// another one with a higher version of the same identifier is not where
    /// the jailbreak said to take it from.
    static func queueMissingPackages(of manifest: BootstrapManifest) async -> String? {
        let center = PackageCenter.default
        let named = Set(manifest.repositories.map(\.url))
        var actions: [ResolutionAction] = []
        var unavailable: [String] = []
        for identity in missingPackages(of: manifest) {
            let offers = center.obtainPackageSummary(with: identity)
            let preferred = offers.filter { named.contains($0.key) }
            if let package = center.newestPackage(of: Array((preferred.isEmpty ? offers : preferred).values)) {
                actions.append(.install(package))
            } else {
                unavailable.append(identity)
            }
        }
        guard unavailable.isEmpty else {
            return String(localized: "No repository offers \(String(list: unavailable)) for this device.")
        }
        // a proposal the queue moved under is solved once more
        for _ in 0 ..< 2 {
            switch await PackageQueue.shared.propose(actions) {
            case let .success(proposal):
                if PackageQueue.shared.commit(proposal) {
                    return nil
                }
            case let .failure(failure):
                return failure.message
            }
        }
        return String(localized: "Packages changed while checking dependencies. Try again.")
    }

    /// Whether the plan is left to the Queue page, where nothing runs until
    /// Execute: it removes something, it carries what the user queued before,
    /// or the system has no dpkg and Bootstrap Install does not fit it.
    static func needsReview(_ plan: ResolutionPlan, of manifest: BootstrapManifest) -> Bool {
        !plan.remove.isEmpty
            || !PackageQueue.shared.actions.allSatisfy { manifest.packages.contains($0.identity) }
            || (!QueueInstallChecks.hasDpkg(plan) && !plan.allowsBootstrapInstall)
    }
}
