/// What your app does around a change to the packages.
///
/// Set the ones you need. An action left nil is not offered in the interface.
/// Every one is called on the main actor.
public nonisolated struct IrisinHooks: Sendable {
    /// Before packages change. Throw to stop the change: nothing has been
    /// touched, and the error's description is shown.
    public var willBeginTransaction: (@MainActor @Sendable (IrisinTransaction) async throws -> Void)?
    /// After packages changed, or failed to. `IrisinInjection` is up to date.
    public var didEndTransaction: (@MainActor @Sendable (IrisinTransactionResult) async -> Void)?
    /// Reload Home Screen, offered after tweaks changed and in Settings.
    public var reloadHomeScreen: (@MainActor @Sendable () async throws -> Void)?
    /// Rebuild Icons, offered after an operation and in Settings.
    public var rebuildIconCache: (@MainActor @Sendable () async throws -> Void)?
    /// Restart Processes, offered after tweaks for particular executables
    /// changed. The names are the ones the tweaks' filters give.
    public var restartProcesses: (@MainActor @Sendable ([String]) async throws -> Void)?

    public init() {}
}

/// A change to the installed packages, by package identity.
public nonisolated struct IrisinTransaction: Equatable, Sendable {
    /// Installed, updated or installed again.
    public let installing: [String]
    public let removing: [String]
}

public nonisolated struct IrisinTransactionResult: Equatable, Sendable {
    public let transaction: IrisinTransaction
    /// A change that failed keeps what it finished before it stopped.
    public let succeeded: Bool
    /// The tweaks as they are now.
    public let injection: IrisinInjection
    /// Whether they are different from before.
    public let injectionChanged: Bool
}
