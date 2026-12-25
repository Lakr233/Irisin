import Foundation
import IrisinInstaller
#if canImport(IcliKit) && !targetEnvironment(simulator)
    import IcliKit
#endif

/// icli, linked into the helper as `IcliKit`: the LaunchServices work
/// `uicache` used to do, the graceful respring `sbreload` used to, and the
/// launchd changes Irisin's own package makes. A module of its own, so that
/// the installer can be linked without it (`SystemAccess.contained`).
public extension SystemAccess {
    #if targetEnvironment(simulator)
        static let live = simulated
    #elseif canImport(IcliKit)
        static let live = SystemAccess(
            registrar: { _ in
                { request in
                    do {
                        return try perform(request)
                    } catch let refusal as IcliError {
                        throw ApplicationRegistrar.Refusal(message: refusal.message)
                    }
                }
            },
            daemonManager: { _ in { try perform($0) } },
            signalProcesses: { ProcessTable.signal(processesNamed: $0, with: $1) }
        )
    #else
        /// icli is built for iOS and tvOS.
        static let live = unavailable
    #endif
}

#if canImport(IcliKit) && !targetEnvironment(simulator)
    private func perform(_ request: ApplicationRegistrar.Request) throws -> [String: Any] {
        switch request {
        case let .register(bundle):
            return try registerApp(bundle)
        case let .unregister(bundle):
            return try unregisterApp(bundle, force: true)
        case let .refresh(directory):
            do {
                return try refreshApps(directory: directory)
            } catch let IcliError.commandFailed(reply) {
                // The incomplete reply still lists what failed;
                // `ApplicationRegistrar.refresh(directory:)` counts it.
                return reply
            }
        case .respring:
            return try IcliKit.respring()
        }
    }

    private func perform(_ request: LaunchDaemon.Request) throws {
        switch request {
        case let .bootstrap(plist, executable):
            // A package upgrade replaces both the plist and daemon. Stop any
            // surviving daemon, boot out the old instance, load the new file,
            // then start it now instead of waiting for the first Mach lookup.
            LaunchDaemon.stopRunningDaemon()
            _ = try loadServices([plist], load: false, override: false)
            try LaunchDaemon.preparePlist(at: plist, executable: executable)
            _ = try loadServices([plist], load: true, override: false)
            _ = try startService(LaunchDaemon.label)
        case let .bootout(plist):
            LaunchDaemon.stopRunningDaemon()
            _ = try loadServices([plist], load: false, override: false)
        }
    }
#endif
