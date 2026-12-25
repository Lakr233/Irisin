import Foundation
import IrisinProtocol

/// What an installer reaches outside its install root, handed to it by
/// whoever starts it. The transaction itself, files and database, is the
/// same everywhere; this is the rest: LaunchServices, launchd, signals, and
/// the maintainer scripts packages bring.
///
/// - `irisin-install` passes `.live` (`IrisinSystem`, where icli is linked).
/// - The simulator's stand-in passes `.simulated`.
/// - A copy inside another app's sandbox passes `.contained`.
/// - The harness gets `.unavailable`, or closures of its own.
public struct SystemAccess: Sendable {
    package typealias Emit = (InstallerEvent) -> Void
    package typealias Registrar = (ApplicationRegistrar.Request) throws -> [String: Any]
    package typealias DaemonManager = (LaunchDaemon.Request) throws -> Void

    package let registrar: @Sendable (@escaping Emit) -> Registrar
    package let daemonManager: @Sendable (@escaping Emit) -> DaemonManager
    package let signalProcesses: @Sendable (String, Int32) -> Int
    /// Whether the installer only places files. It then starts no process:
    /// a package's scripts, its apps and its launch daemons are left alone,
    /// each with a warning, and the maintenance jobs are refused.
    package let isContained: Bool

    package init(
        registrar: @escaping @Sendable (@escaping Emit) -> Registrar,
        daemonManager: @escaping @Sendable (@escaping Emit) -> DaemonManager,
        signalProcesses: @escaping @Sendable (String, Int32) -> Int,
        isContained: Bool = false
    ) {
        self.registrar = registrar
        self.daemonManager = daemonManager
        self.signalProcesses = signalProcesses
        self.isContained = isContained
    }

    /// Nothing to reach: a Mac has no home screen to tell.
    public static let unavailable = SystemAccess(
        registrar: { _ in { _ in throw ApplicationRegistrar.Refusal(message: "icli is not available on this platform") } },
        daemonManager: { _ in { _ in throw CocoaError(.featureUnsupported) } },
        signalProcesses: { ProcessTable.signal(processesNamed: $0, with: $1) }
    )

    /// The simulator shares the Mac's process table and its home screen is
    /// not ours to change: a real signal would reach the host's sharingd and
    /// every booted simulator's SpringBoard. Every request is announced and
    /// answered as done.
    public static let simulated = SystemAccess(
        registrar: { emit in
            { request in
                emit(.notice("Simulator: \(request) was not carried out"))
                return [:]
            }
        },
        daemonManager: { emit in
            { request in emit(.notice("Simulator: \(request) was not carried out")) }
        },
        signalProcesses: { _, _ in 1 }
    )

    /// Inside another app's sandbox, as that app's user: files and the
    /// database, and nothing else.
    public static let contained = SystemAccess(
        registrar: unavailable.registrar,
        daemonManager: unavailable.daemonManager,
        signalProcesses: { _, _ in 0 },
        isContained: true
    )
}
