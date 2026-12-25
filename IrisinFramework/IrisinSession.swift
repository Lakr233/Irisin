public import UIKit
import AptRepository
import Dog
import IrisinClient
import IrisinInstaller
import IrisinProtocol

/// Irisin inside your app: repositories, downloads, dependencies, installing
/// and removing, with its own interface.
///
/// Start it once, early, and keep the session:
///
///     let session = try await IrisinSession.start(configuration)
///     session.present(from: controller)
///
/// Everything happens in your process and in the directories you named. No
/// process is started, nothing outside them is touched, and no tweak is
/// loaded: that is yours to do from `injection`.
@MainActor
public final class IrisinSession {
    /// The session of this process, once `start` has returned.
    public private(set) static var current: IrisinSession?
    private static var isStarting = false

    /// What your app does around a change. Can be set at any time.
    public var hooks: IrisinHooks

    /// The tweaks that are installed.
    public private(set) var injection: IrisinInjection

    private let host: EmbeddedHost
    private var interface: EmbeddedInterfaceController?
    /// Executables the tweaks of the last change name.
    private var affectedProcesses: [String] = []
    private var backgroundTask = UIBackgroundTaskIdentifier.invalid

    /// Prepares the directories, finishes what an interrupted change left
    /// undone, and reads the catalogue. Can be tried again when it throws.
    public static func start(
        _ configuration: IrisinConfiguration,
        hooks: IrisinHooks = IrisinHooks()
    ) async throws -> IrisinSession {
        guard current == nil, !isStarting else { throw IrisinError.alreadyStarted }
        isStarting = true
        defer { isStarting = false }

        let host = try EmbeddedHost(configuration)
        let preparation = await prepare(host)
        // everything after this reads where it is from `HostEnvironment`
        EmbeddedHost.adopt(host)

        AppEnvironment.prepare()
        if let preparation {
            // the interface still opens: the next change tries again and says why
            Dog.shared.join("IrisinKit", "the library could not be prepared: \(preparation)", level: .error)
        }
        HostInterface.prepare()
        AppBootstrap.start()
        _ = await AppBootstrap.finished()

        let session = await IrisinSession(host: host, hooks: hooks)
        session.addFirstRepositories(configuration.repositories)
        current = session
        return session
    }

    @concurrent
    private nonisolated static func prepare(_ host: EmbeddedHost) async -> (any Error)? {
        do {
            let system = ProcessInfo.processInfo.operatingSystemVersion
            var version = "\(system.majorVersion).\(system.minorVersion)"
            if system.patchVersion > 0 {
                version += ".\(system.patchVersion)"
            }
            try InProcessInstaller.contained(installRoot: host.installRoot)
                .prepare(firmware: version, architecture: host.architecture)
            return nil
        } catch {
            return error
        }
    }

    private init(host: EmbeddedHost, hooks: IrisinHooks) async {
        self.host = host
        self.hooks = hooks
        injection = await Self.readInjection(host)
    }

    // MARK: - INTERFACE

    var interfaceController: UIViewController? {
        interface
    }

    /// Whether Irisin's interface is on screen.
    public var isPresented: Bool {
        interface?.presentingViewController != nil
    }

    /// Whether packages are being changed. Closing the interface does not
    /// stop that; ending the process does, and the next `start` undoes the
    /// step it was in.
    public var isChangingPackages: Bool {
        Installer.shared.inProcessingQueue
    }

    /// Shows Irisin over the whole screen. Its close button dismisses it.
    public func present(
        from controller: UIViewController,
        animated: Bool = true,
        completion: (() -> Void)? = nil
    ) {
        guard !isPresented else {
            completion?()
            return
        }
        let interface = interface ?? EmbeddedInterfaceController()
        self.interface = interface
        controller.present(interface, animated: animated, completion: completion)
    }

    public func dismiss(animated: Bool = true, completion: (() -> Void)? = nil) {
        guard let presenter = interface?.presentingViewController else {
            completion?()
            return
        }
        presenter.dismiss(animated: animated, completion: completion)
    }

    /// Shows the page of a `.deb` file, from which it can be installed,
    /// presenting Irisin first when it is not on screen. The file stays where
    /// it is.
    public func open(package file: URL, from controller: UIViewController) {
        present(from: controller) { [weak self] in
            self?.interface?.open(package: file)
        }
    }

    // MARK: - REPOSITORIES

    private static let addedRepositoriesStore = Stored(key: "embedded.addedRepositories", defaultValue: false)

    private func addFirstRepositories(_ lines: [String]?) {
        guard !Self.addedRepositoriesStore.wrappedValue else { return }
        Self.addedRepositoriesStore.wrappedValue = true
        for line in lines ?? RecommendedRepositories.lines {
            guard let source = RepositorySource(line: line) else {
                Dog.shared.join("IrisinKit", "not a repository: \(line)", level: .error)
                continue
            }
            RepositoryCenter.default.registerRepository(source)
        }
    }

    // MARK: - CHANGES

    func willBegin(_ transaction: InstallerJob.Transaction) async throws {
        try await hooks.willBeginTransaction?(.init(transaction))
        // iOS gives an app that leaves the screen half a minute to finish
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "IrisinTransaction") { [weak self] in
            self?.endBackgroundTask()
        }
    }

    func didEnd(_ transaction: InstallerJob.Transaction, succeeded: Bool) async {
        let previous = injection
        injection = await Self.readInjection(host)
        let changed = injection.generation != previous.generation
        affectedProcesses = Self.executables(changedBetween: previous, and: injection)
        await hooks.didEndTransaction?(.init(
            transaction: .init(transaction),
            succeeded: succeeded,
            injection: injection,
            injectionChanged: changed
        ))
        endBackgroundTask()
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }

    var canRestartProcesses: Bool {
        hooks.restartProcesses != nil && !affectedProcesses.isEmpty
    }

    func restartProcesses() async throws {
        try await hooks.restartProcesses?(affectedProcesses)
    }

    private nonisolated static func executables(
        changedBetween previous: IrisinInjection,
        and current: IrisinInjection
    ) -> [String] {
        let changed = previous.plugins.filter { !current.plugins.contains($0) }
            + current.plugins.filter { !previous.plugins.contains($0) }
        return Set(changed.flatMap { $0.filter?.executables ?? [] }).sorted()
    }

    /// Brings the manifest up to date and reads it. One that cannot be
    /// written leaves the tweaks readable here all the same.
    @concurrent
    private nonisolated static func readInjection(_ host: EmbeddedHost) async -> IrisinInjection {
        let manifest: InjectionManifest
        do {
            manifest = try InjectionManifest.update(at: host.installRoot, architecture: host.architecture)
        } catch {
            Dog.shared.join("IrisinKit", "the injection manifest could not be written: \(error)", level: .error)
            manifest = InjectionManifest.read(at: host.installRoot) ?? .empty(architecture: host.architecture)
        }
        return IrisinInjection(manifest, root: host.installRoot)
    }
}

private nonisolated extension IrisinTransaction {
    init(_ transaction: InstallerJob.Transaction) {
        self.init(installing: transaction.install.map(\.identity), removing: transaction.remove)
    }
}
