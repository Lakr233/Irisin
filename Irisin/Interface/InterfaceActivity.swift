import AptRepository
import UIKit

/// What the interface does as it comes to the front and leaves it.
final class InterfaceActivity {
    private let reloadThrottle = Throttler(minimumDelay: 0.5)

    func becameActive() {
        // at launch the first read is `load()`'s own, and a second one right
        // behind it reads the same file
        guard AppBootstrap.isFinished else { return }
        reloadThrottle.throttle {
            Task {
                await PackageCenter.default.reloadLocalPackages()
            }
        }
        // back after a while away: what went out of date meanwhile is
        // refreshed now, not at the next minute's look
        AutomaticRefresh.check()
    }

    /// A repository added, changed or deleted a moment ago is written behind
    /// whatever refresh holds the database: the app stays up until it is,
    /// or the next launch reads the repositories as they were.
    func enteredBackground() {
        let application = UIApplication.shared
        let background = BackgroundTask()
        background.identifier = application.beginBackgroundTask(withName: "RepositoryWrites") {
            background.end()
        }
        Task {
            await RepositoryCenter.default.writesLanded()
            background.end()
        }
    }

    /// One background task's identifier, ended once whichever of the work
    /// and the system's deadline comes first.
    private final class BackgroundTask {
        var identifier = UIBackgroundTaskIdentifier.invalid

        func end() {
            guard identifier != .invalid else { return }
            UIApplication.shared.endBackgroundTask(identifier)
            identifier = .invalid
        }
    }
}
