import AptRepository
import Foundation

extension Downloads {
    nonisolated enum Arrival: Equatable {
        case running, here
        case failed(String)
        /// The queue starts every download it needs; one that is neither done
        /// nor running was stopped from outside.
        case stopped
    }

    /// While a download runs, its status may still be the last one's: the old
    /// error until a retry first reports, and the old file while a cache that
    /// no longer verifies is downloaded again.
    nonisolated static func arrival(status: Status?, isDownloading: Bool) -> Arrival {
        if isDownloading {
            .running
        } else if let reason = status?.errorDescription {
            .failed(reason)
        } else if status?.file != nil {
            .here
        } else {
            .stopped
        }
    }

    /// Waits until every one of these packages is on disk, or answers the
    /// first download's failure. Stops when `plan` is no longer the queue's.
    /// The queue page and a browser's confirmed plan both wait here.
    func awaitFiles(
        of packages: [Package],
        in plan: UUID,
        progress: @MainActor () -> Void = {}
    ) async -> String? {
        // ponytail: polls the statuses four times a second; a publisher on
        // the statuses if the tick ever shows
        while !Task.isCancelled, PackageQueue.shared.plan?.id == plan {
            let arrivals = packages.map { package in
                let url = package.obtainDownloadLink()
                return Self.arrival(status: status(for: url), isDownloading: isDownloading(url))
            }
            for case let .failed(reason) in arrivals {
                return reason
            }
            if arrivals.allSatisfy({ $0 == .here }) {
                return nil
            }
            if arrivals.contains(.stopped) {
                return String(localized: "The download was interrupted.")
            }
            progress()
            try? await Task.sleep(continuousSeconds: 0.25)
        }
        return nil
    }
}
