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
    /// the app launched. It comes up once a launch; after Not Now, or Close on
    /// an installation that failed, it waits for the next one.
    static var wasShown = false

    /// The last manifest this device had all of.
    private static let carriedOutStore = Stored<BootstrapManifest?>(
        key: "bootstrap.carriedOutManifest",
        defaultValue: nil
    )
    /// The blocked updates that are a manifest's and not the user's.
    private static let blockedStore = Stored<[String]>(key: "bootstrap.blockedUpdates", defaultValue: [])
    private static var isLoaded = false
    private static var subscription: AnyCancellable?

    /// Reads the manifest, once per process and once the engines are up.
    static func load() {
        guard !isLoaded else { return }
        isLoaded = true
        // one the user unblocked is no manifest's any more: blocked again, it
        // is the user's
        let blocked = PackageCenter.default.blockedUpdateTable
        blockedStore.wrappedValue.removeAll { !blocked.contains($0) }
        guard let manifest = BootstrapManifest.current, manifest != carriedOutStore.wrappedValue else { return }
        pending = manifest
        // an operation reads the installed packages back, which posts this,
        // before its page offers a button that may end the app
        subscription = NotificationCenter.default.publisher(for: PackageCenter.packageRecordChanged)
            .receive(on: DispatchQueue.main)
            .sink { _ in settle() }
        settle()
    }

    /// Records the pending manifest once the device has all of it, and keeps
    /// the packages it names a version of from being updated. Once: a user who
    /// unblocks one afterwards is not overruled.
    static func settle() {
        guard let manifest = pending, missingPackages(of: manifest).isEmpty else { return }
        manifest.blockUpdates(in: &PackageCenter.default.blockedUpdateTable, own: &blockedStore.wrappedValue)
        carriedOutStore.wrappedValue = manifest
        pending = nil
        subscription = nil
        Dog.shared.join("Bootstrap", "manifest carried out", level: .info)
    }

    static func missingPackages(of manifest: BootstrapManifest) -> [BootstrapManifest.Package] {
        manifest.missing { identity in
            let installed = PackageCenter.default.obtainPackageInstallationInfo(with: identity)?.representObject
            // configured, not only unpacked: a run that stopped partway leaves
            // a package dpkg lists and the user cannot use
            guard installed?.latestMetadata?["status"]?.hasSuffix(" installed") == true else { return nil }
            return installed?.latestVersion
        }
    }

    /// Queues the packages that are missing, which starts their downloads. The
    /// repositories the user has are read again first, since what a catalogue
    /// from days ago points at may be gone. When those cannot do it, for a
    /// package or for something one depends on, the ones onboarding recommends
    /// are added, which the jailbreak may write too (`RecommendedRepositories`).
    /// Why it could not, or nil.
    static func queueMissingPackages(of manifest: BootstrapManifest) async -> String? {
        let center = RepositoryCenter.default
        center.dispatchForceUpdateRequestOnAll()
        await refreshed(center.obtainRepositoryUrls())
        guard let failure = await solve(manifest) else { return nil }

        let recommended = RecommendedRepositories.lines
            .compactMap(RepositorySource.init(line:))
            .filter { center.repositories[$0.url] == nil }
        guard !recommended.isEmpty else { return failure }
        recommended.forEach { center.registerRepository($0) }
        await refreshed(recommended.map(\.url))
        return await solve(manifest)
    }

    /// Returns once each has been read or has failed. One that failed stays
    /// added, as one the user adds does.
    private static func refreshed(_ repositories: [URL]) async {
        let center = RepositoryCenter.default
        while !Task.isCancelled, repositories.contains(where: { center.isRepositoryPreparedForUpdate(withUrl: $0) }) {
            try? await Task.sleep(continuousSeconds: 0.25)
        }
    }

    /// The repositories the last refresh did not reach, a line for each
    /// reason: any of them may be the one with the package.
    private static func unreadRepositories() -> [String] {
        let unread = RepositoryCenter.default.repositories.values.compactMap { repository -> (String, String)? in
            guard let report = repository.refreshReport, report.didNotConnect || repository.packageCount == 0,
                  let issue = report.issues.first
            else { return nil }
            let refreshed = report.date.formatted(date: .abbreviated, time: .shortened)
            return (issue.sentence(refreshed: refreshed), repository.nickName)
        }
        return Dictionary(grouping: unread, by: \.0)
            .map { reason, repositories in "\(String(list: repositories.map(\.1).sorted())): \(reason)" }
            .sorted()
    }

    /// The build to install: the version asked for, or the newest. From a
    /// recommended repository when one has it: another with a higher version of
    /// the same identifier is not where the jailbreak expects it from.
    private static func offer(of package: BootstrapManifest.Package) -> Package? {
        let center = PackageCenter.default
        var offers = Array(center.obtainPackageSummary(with: package.identity).values)
        if let version = package.version {
            offers = offers.compactMap { center.trim(package: $0, toVersion: version) }
        }
        let recommended = Set(RecommendedRepositories.lines.compactMap(RepositorySource.init(line:)).map(\.url))
        return center.newestPackage(of: offers.filter { $0.repoRef.map(recommended.contains) == true })
            ?? center.newestPackage(of: offers)
    }

    private static func solve(_ manifest: BootstrapManifest) async -> String? {
        let missing = missingPackages(of: manifest)
        let unavailable = missing.filter { offer(of: $0) == nil }
        guard unavailable.isEmpty else {
            let names = unavailable.map { [$0.identity, $0.version].compactMap(\.self).joined(separator: " ") }
            return ([String(localized: "No repository offers \(String(list: names)) for this device.")]
                + unreadRepositories()).joined(separator: "\n")
        }
        // what a run before this one left is what gets solved
        await PackageQueue.shared.settled()
        // a proposal the queue moved under is solved once more
        for _ in 0 ..< 2 {
            switch await PackageQueue.shared.propose(missing.compactMap(offer).map(ResolutionAction.install)) {
            case let .success(proposal):
                if PackageQueue.shared.commit(proposal) {
                    return nil
                }
            case let .failure(failure):
                return ([failure.message] + unreadRepositories()).joined(separator: "\n")
            }
        }
        return String(localized: "Packages changed while checking dependencies. Try again.")
    }

    /// Whether the plan is left to the Queue page, where nothing runs until
    /// Execute: it removes something, it carries what the user queued before,
    /// or the system has no dpkg and Bootstrap Install does not fit it.
    static func needsReview(_ plan: ResolutionPlan, of manifest: BootstrapManifest) -> Bool {
        let named = Set(manifest.packages.map(\.identity))
        return !plan.remove.isEmpty
            || !PackageQueue.shared.actions.allSatisfy { named.contains($0.identity) }
            || (!QueueInstallChecks.hasDpkg(plan) && !plan.allowsBootstrapInstall)
    }
}
