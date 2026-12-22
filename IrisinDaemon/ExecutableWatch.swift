import Darwin
import Dispatch

/// Ends the old daemon after its executable is replaced or removed.
///
/// dpkg renames a new file over the old one. The running image remains valid,
/// but its opened inode eventually loses its last name. Watching that inode,
/// rather than the path, distinguishes replacement/removal from an unrelated
/// directory change. The registration check closes the race between `open`
/// and kqueue registration, and a lightweight periodic `fstat` poll catches
/// replacement on environments (such as iDroid) where `EVFILT_VNODE` does not
/// deliver unlink events for `O_EVTONLY` descriptors.
final class ExecutableWatch: @unchecked Sendable {
    private static let defaultPollInterval: DispatchTimeInterval = .milliseconds(500)

    private let watchQueue: DispatchQueue
    private let descriptor: Int32
    private let source: DispatchSourceFileSystemObject
    private let pollTimer: DispatchSourceTimer
    private let onUnlinked: @Sendable () -> Void
    private var triggered = false

    init?(
        path: String,
        queue: DispatchQueue,
        pollInterval: DispatchTimeInterval = ExecutableWatch.defaultPollInterval,
        onUnlinked: @escaping @Sendable () -> Void
    ) {
        let descriptor = open(path, O_EVTONLY | O_CLOEXEC)
        guard descriptor >= 0 else { return nil }
        let watchQueue = DispatchQueue(
            label: "wiki.qaq.irisin.daemon.executable-watch",
            qos: .utility,
            target: queue
        )
        self.watchQueue = watchQueue
        self.descriptor = descriptor
        self.onUnlinked = onUnlinked
        source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor,
            eventMask: [.delete, .link, .rename, .revoke],
            queue: watchQueue
        )
        pollTimer = DispatchSource.makeTimerSource(queue: watchQueue)
        source.setEventHandler { [weak self] in self?.checkLinkCount() }
        source.setRegistrationHandler { [weak self] in self?.checkLinkCount() }
        source.setCancelHandler { close(descriptor) }
        pollTimer.schedule(deadline: .now() + pollInterval, repeating: pollInterval, leeway: .milliseconds(250))
        pollTimer.setEventHandler { [weak self] in self?.checkLinkCount() }
        source.resume()
        pollTimer.resume()
    }

    deinit {
        pollTimer.cancel()
        source.cancel()
    }

    private func checkLinkCount() {
        guard !triggered, !source.isCancelled else { return }
        var status = stat()
        guard fstat(descriptor, &status) == 0, status.st_nlink == 0 else { return }
        triggered = true
        pollTimer.cancel()
        source.cancel()
        onUnlinked()
    }
}
