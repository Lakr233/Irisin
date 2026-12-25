import Darwin
import Foundation
import IrisinInstaller
import IrisinProtocol

/// What answers for `irisind` and `irisin-install` where neither exists: the
/// same `InstallerRunner` the helper runs, in this process, against a
/// directory of the app's own.
///
/// Everything above the transport is what a device with a daemon runs: the
/// job takes the trip through JSON the helper's standard input gives it, the
/// transcript is the helper's events on a pipe, and `JobTranscript` reads the
/// other end.
public struct InProcessInstaller: Sendable {
    public let installRoot: String
    let layout: BootstrapLayout
    let system: SystemAccess

    /// Inside another app's sandbox: `installRoot` is the packages' `/`, no
    /// process is started and nothing outside it is touched. The directory
    /// exists by now.
    public static func contained(installRoot: String) -> InProcessInstaller {
        let installRoot = ProcessPath.canonical(installRoot) ?? installRoot
        return InProcessInstaller(
            installRoot: installRoot,
            layout: BootstrapLayout(kind: .contained(root: installRoot)),
            system: .contained
        )
    }

    /// Before the first job, and before anything reads the package database:
    /// undoes what an interrupted run left, records this iOS as the
    /// `firmware` package and makes the directories tweaks go to. `contained`
    /// only.
    public func prepare(firmware: String, architecture: String) throws {
        try ContainedRoot.prepare(at: installRoot, firmware: firmware, architecture: architecture)
    }

    func run(_ job: InstallerJob, descriptor: Int32?) throws -> JobTranscript {
        let job = try InstallerJob.decode(job.encoded())
        // the file stays open for the job as the daemon's copy of it
        // does, whatever the caller does with its own
        let file = descriptor.map { dup($0) }
        var ends: [Int32] = [-1, -1]
        guard pipe(&ends) == 0 else {
            throw IrisinFailure(code: .operationFailed, systemError: errno)
        }
        // The helper ignores SIGPIPE so a reader that went away cannot kill
        // a half-finished transaction; here the writer is the app itself.
        _ = fcntl(ends[1], F_SETNOSIGPIPE, 1)
        let output = FileHandle(fileDescriptor: ends[1], closeOnDealloc: true)
        let emit: @Sendable (InstallerEvent) -> Void = { event in
            try? output.write(contentsOf: Data((InstallerOutput.encode(event) + "\n").utf8))
        }
        // A thread of its own, as the helper is a process of its own: the
        // runner blocks until the transaction is over.
        Thread.detachNewThread { [installRoot, layout, system] in
            emit(.started(.init(job: job.name, uid: getuid(), installRoot: installRoot)))
            let runner = InstallerRunner(installRoot: installRoot, layout: layout, system: system, emit: emit)
            if let file {
                // the repack closes it
                runner.repackDescriptor = file
            }
            let status = runner.run(job)
            emit(.exit(status))
            try? output.close()
        }
        return JobTranscript(identifier: UInt64.random(in: 1 ... .max), descriptor: ends[0])
    }
}
