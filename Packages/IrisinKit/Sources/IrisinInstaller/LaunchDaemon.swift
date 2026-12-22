import Darwin
import Foundation
import IrisinProtocol
#if canImport(IcliKit) && !targetEnvironment(simulator)
    import IcliKit
#endif

/// The two launchd changes Irisin's own package may make. The plist path is
/// derived by `InstallerRunner`; neither the app nor a package supplies it.
struct LaunchDaemon {
    private static let label = "wiki.qaq.irisind"
    static let daemonProcessName = "irisind"

    enum Request: Equatable {
        case bootstrap(plist: String, executable: String)
        case bootout(plist: String)
    }

    let perform: (Request) throws -> Void

    /// launchd reads kernel paths; unlike the bootstrap's launchctl, IcliKit
    /// does not translate rootful program paths for RootHide.
    ///
    /// RootHide renames the bootstrap root at every jailbreak and its
    /// launchctl then rewrites each plist here (`plistpatch.m`): one marked
    /// `__Patched` has the old root taken off its paths before the new one is
    /// put on, one without the mark only gets the new root in front. A kernel
    /// path written without the mark comes out as new root + old root and the
    /// daemon never starts again. launchd itself ignores the key.
    static func preparePlist(at path: String, executable: String) throws {
        let url = URL(fileURLWithPath: path)
        let data = try Data(contentsOf: url)
        guard var plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw CocoaError(.propertyListReadCorrupt)
        }
        plist["ProgramArguments"] = [executable]
        plist["__Patched"] = true
        let updated = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try updated.write(to: url, options: .atomic)
    }

    /// Stops any surviving `irisind` before asking launchd to boot out the
    /// service. On environments where `EVFILT_VNODE` does not wake
    /// `ExecutableWatch` and launchd's bootout termination fails with
    /// `ENOTSUP` (such as iDroid), a running `irisind` leaves the service
    /// languishing and blocks unload indefinitely. `SIGKILL` at once, as
    /// launchd itself does here: the daemon keeps no state, and a `SIGTERM`
    /// does not end it before its idle exit, so asking first only waits.
    static func stopRunningDaemon(
        runningPIDs: () -> [pid_t] = { ProcessTable.processIdentifiers(named: daemonProcessName) },
        sendSignal: (pid_t, Int32) -> Int32 = Darwin.kill,
        sleep: (TimeInterval) -> Void = Thread.sleep(forTimeInterval:)
    ) {
        var killed: Set<pid_t> = []
        for _ in 0 ..< 200 {
            let running = runningPIDs()
            guard !running.isEmpty else { return }
            // The job is still loaded: a client that reconnects has launchd
            // start another daemon under a new pid.
            for pid in running where killed.insert(pid).inserted {
                _ = sendSignal(pid, SIGKILL)
            }
            sleep(0.01)
        }
    }

    #if targetEnvironment(simulator)
        static func live(emit: @escaping (InstallerEvent) -> Void) -> (Request) throws -> Void {
            { request in
                emit(.notice("Simulator: \(request) was not carried out"))
            }
        }

    #elseif canImport(IcliKit)
        static func live(emit _: @escaping (InstallerEvent) -> Void) -> (Request) throws -> Void {
            { request in
                switch request {
                case let .bootstrap(plist, executable):
                    // A package upgrade replaces both the plist and daemon.
                    // Stop any surviving daemon, boot out the old instance,
                    // load the new file, then start it now instead of waiting
                    // for the first Mach lookup.
                    stopRunningDaemon()
                    _ = try loadServices([plist], load: false, override: false)
                    try preparePlist(at: plist, executable: executable)
                    _ = try loadServices([plist], load: true, override: false)
                    _ = try startService(Self.label)
                case let .bootout(plist):
                    stopRunningDaemon()
                    _ = try loadServices([plist], load: false, override: false)
                }
            }
        }

    #else
        static func live(emit _: @escaping (InstallerEvent) -> Void) -> (Request) throws -> Void {
            { _ in throw CocoaError(.featureUnsupported) }
        }
    #endif
}
